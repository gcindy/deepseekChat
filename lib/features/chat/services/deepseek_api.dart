import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../../core/constants/api_constants.dart';
import '../models/chat_message.dart';

/// One SSE delta from DeepSeek / OpenAI-compatible streaming.
class ChatStreamChunk {
  const ChatStreamChunk({
    this.contentDelta,
    this.reasoningDelta,
    this.finishReason,
    this.rawError,
  });

  final String? contentDelta;
  final String? reasoningDelta;
  final String? finishReason;
  final String? rawError;

  bool get isDone => finishReason != null;
  bool get hasText =>
      (contentDelta != null && contentDelta!.isNotEmpty) ||
      (reasoningDelta != null && reasoningDelta!.isNotEmpty);
}

class DeepSeekApiException implements Exception {
  DeepSeekApiException(this.message, {this.statusCode, this.isTokenLimit = false});

  final String message;
  final int? statusCode;
  final bool isTokenLimit;

  @override
  String toString() => message;
}

/// One currency bucket from GET /user/balance.
class BalanceInfo {
  const BalanceInfo({
    required this.currency,
    required this.totalBalance,
    required this.grantedBalance,
    required this.toppedUpBalance,
  });

  final String currency;
  final String totalBalance;
  final String grantedBalance;
  final String toppedUpBalance;

  factory BalanceInfo.fromJson(Map<String, dynamic> json) {
    return BalanceInfo(
      currency: json['currency']?.toString() ?? '',
      totalBalance: json['total_balance']?.toString() ?? '0',
      grantedBalance: json['granted_balance']?.toString() ?? '0',
      toppedUpBalance: json['topped_up_balance']?.toString() ?? '0',
    );
  }
}

/// Account balance payload from DeepSeek.
class UserBalance {
  const UserBalance({
    required this.isAvailable,
    required this.balanceInfos,
  });

  final bool isAvailable;
  final List<BalanceInfo> balanceInfos;

  /// Prefer CNY when present, otherwise first entry.
  BalanceInfo? get primary {
    if (balanceInfos.isEmpty) return null;
    for (final info in balanceInfos) {
      if (info.currency.toUpperCase() == 'CNY') return info;
    }
    return balanceInfos.first;
  }

  factory UserBalance.fromJson(Map<String, dynamic> json) {
    final raw = json['balance_infos'];
    final infos = <BalanceInfo>[];
    if (raw is List) {
      for (final item in raw) {
        if (item is Map<String, dynamic>) {
          infos.add(BalanceInfo.fromJson(item));
        } else if (item is Map) {
          infos.add(BalanceInfo.fromJson(Map<String, dynamic>.from(item)));
        }
      }
    }
    return UserBalance(
      isAvailable: json['is_available'] == true,
      balanceInfos: infos,
    );
  }
}

/// DeepSeek Chat Completions client with SSE streaming.
class DeepSeekApi {
  DeepSeekApi(this._dio);

  final Dio _dio;

  /// GET /user/balance — current balance and granted / topped-up quota.
  Future<UserBalance> getUserBalance({required String apiKey}) async {
    if (apiKey.trim().isEmpty) {
      throw DeepSeekApiException('请先配置 DeepSeek API Key');
    }

    try {
      final response = await _dio.get<Map<String, dynamic>>(
        ApiConstants.userBalancePath,
        options: Options(
          headers: {
            'Authorization': 'Bearer $apiKey',
            'Accept': 'application/json',
          },
        ),
      );
      final data = response.data;
      if (data == null) {
        throw DeepSeekApiException('余额查询返回为空');
      }
      return UserBalance.fromJson(data);
    } on DioException catch (e) {
      throw _mapDioException(e);
    }
  }

  /// Streams assistant tokens until `[DONE]`, cancel, or error.
  ///
  /// When any message has file / vision parts, uses [ApiConstants.modelFlash]
  /// (DeepSeek Files / Vision requirement).
  Stream<ChatStreamChunk> streamChat({
    required String apiKey,
    required List<ChatMessage> messages,
    required bool deepThink,
    bool webSearch = false,
    CancelToken? cancelToken,
  }) async* {
    if (apiKey.trim().isEmpty) {
      throw DeepSeekApiException('请先配置 DeepSeek API Key');
    }

    final hasFiles = messages.any((m) => m.hasAttachments);
    final String model;
    if (hasFiles) {
      model = ApiConstants.modelFlash;
    } else if (deepThink) {
      model = ApiConstants.modelReasoner;
    } else {
      model = ApiConstants.modelChat;
    }

    final payloadMessages = <Map<String, dynamic>>[
      if (webSearch)
        {
          'role': 'system',
          'content':
              '你可以使用最新的公开知识回答问题；若不确定时效性，请明确说明依据与局限。',
        },
      ...messages
          .where(
            (m) =>
                m.role != ChatRole.system &&
                m.status != MessageStatus.error &&
                (m.content.trim().isNotEmpty || m.hasAttachments),
          )
          .map((m) => m.toApiJson()),
    ];

    Response<ResponseBody> response;
    try {
      response = await _dio.post<ResponseBody>(
        ApiConstants.chatCompletionsPath,
        data: {
          'model': model,
          'messages': payloadMessages,
          'stream': true,
        },
        options: Options(
          responseType: ResponseType.stream,
          receiveTimeout: Duration.zero,
          headers: {
            'Authorization': 'Bearer $apiKey',
            'Accept': 'text/event-stream',
            'Cache-Control': 'no-cache',
          },
        ),
        cancelToken: cancelToken,
      );
    } on DioException catch (e) {
      throw _mapDioException(e);
    }

    final body = response.data;
    if (body == null) {
      throw DeepSeekApiException('空响应，请稍后重试');
    }

    final buffer = StringBuffer();
    await for (final Uint8List bytes in body.stream) {
      buffer.write(utf8.decode(bytes, allowMalformed: true));

      // SSE events are separated by blank lines; keep incomplete tail in buffer.
      final text = buffer.toString();
      final parts = text.split('\n');
      buffer.clear();

      // Last segment may be incomplete (no trailing newline).
      if (!text.endsWith('\n')) {
        buffer.write(parts.removeLast());
      }

      for (final rawLine in parts) {
        final line = rawLine.trimRight();
        if (line.isEmpty || line.startsWith(':')) continue;

        if (!line.startsWith('data:')) continue;
        final data = line.substring(5).trimLeft();
        if (data.isEmpty) continue;

        if (data == '[DONE]') {
          yield const ChatStreamChunk(finishReason: 'stop');
          return;
        }

        try {
          final json = jsonDecode(data) as Map<String, dynamic>;
          if (json['error'] != null) {
            final err = json['error'];
            final msg = err is Map
                ? (err['message'] as String? ?? err.toString())
                : err.toString();
            throw DeepSeekApiException(msg);
          }

          final choices = json['choices'] as List<dynamic>?;
          if (choices == null || choices.isEmpty) continue;

          final choice = choices.first as Map<String, dynamic>;
          final delta = choice['delta'] as Map<String, dynamic>? ?? {};
          final finish = choice['finish_reason'] as String?;

          final content = delta['content'] as String?;
          final reasoning = delta['reasoning_content'] as String?;

          if ((content != null && content.isNotEmpty) ||
              (reasoning != null && reasoning.isNotEmpty) ||
              finish != null) {
            yield ChatStreamChunk(
              contentDelta: content,
              reasoningDelta: reasoning,
              finishReason: finish,
            );
          }

          if (finish != null) {
            return;
          }
        } on DeepSeekApiException {
          rethrow;
        } on FormatException {
          // Ignore malformed partial JSON; wait for more bytes.
        }
      }
    }
  }

  DeepSeekApiException _mapDioException(DioException e) {
    if (e.type == DioExceptionType.cancel) {
      throw e;
    }

    final status = e.response?.statusCode;
    final data = e.response?.data;
    String? serverMessage;
    if (data is Map) {
      final err = data['error'];
      if (err is Map) {
        serverMessage = err['message']?.toString();
      } else if (err != null) {
        serverMessage = err.toString();
      }
    } else if (data is String && data.isNotEmpty) {
      serverMessage = data;
    }

    final lower = (serverMessage ?? e.message ?? '').toLowerCase();
    final tokenLimit = status == 400 &&
            (lower.contains('context') ||
                lower.contains('token') ||
                lower.contains('maximum')) ||
        status == 413 ||
        lower.contains('max_tokens') ||
        lower.contains('context_length');

    if (e.type == DioExceptionType.connectionTimeout ||
        e.type == DioExceptionType.receiveTimeout ||
        e.type == DioExceptionType.sendTimeout ||
        e.type == DioExceptionType.connectionError) {
      return DeepSeekApiException(
        '网络连接失败，请检查网络后重试',
        statusCode: status,
      );
    }

    if (status == 401) {
      return DeepSeekApiException(
        'API Key 无效或已过期，请重新配置',
        statusCode: status,
      );
    }

    if (status == 402 || tokenLimit) {
      return DeepSeekApiException(
        serverMessage ?? 'Token 超限或余额不足，请缩短上下文后重试',
        statusCode: status,
        isTokenLimit: true,
      );
    }

    if (status == 429) {
      return DeepSeekApiException(
        '请求过于频繁，请稍后再试',
        statusCode: status,
      );
    }

    return DeepSeekApiException(
      serverMessage ?? '请求失败（${status ?? e.type.name}），请重试',
      statusCode: status,
      isTokenLimit: tokenLimit,
    );
  }
}
