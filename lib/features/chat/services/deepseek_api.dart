import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' show Locale;

import 'package:dio/dio.dart';

import '../../../core/constants/api_constants.dart';
import '../models/chat_message.dart';
import '../models/token_usage.dart';
import '../models/web_search.dart';
import 'pricing.dart';
import 'user_metadata.dart';

/// One SSE delta from DeepSeek / OpenAI-compatible streaming.
class ChatStreamChunk {
  const ChatStreamChunk({
    this.contentDelta,
    this.reasoningDelta,
    this.finishReason,
    this.rawError,
    this.searchActivity,
    this.sources,
    this.citations,
    this.serverToolCalls,
    this.title,
    this.usage,
  });

  final String? contentDelta;
  final String? reasoningDelta;
  final String? finishReason;
  final String? rawError;

  /// Latest live tool activity derived from `server_tool_event`.
  final SearchActivity? searchActivity;

  /// Deduped sources from a completed tool call or final payload.
  final List<WebSource>? sources;

  /// Final `annotations` (url citations), only on finish chunk.
  final List<UrlCitation>? citations;

  /// Final `server_tool_calls` for persistence / multi-turn echo.
  final List<Map<String, dynamic>>? serverToolCalls;

  /// Conversation title from `title.enabled` (last chunk only).
  final String? title;

  /// Token usage from the final SSE chunk (`stream_options.include_usage`).
  final TokenUsage? usage;

  bool get isDone => finishReason != null;
  bool get hasText =>
      (contentDelta != null && contentDelta!.isNotEmpty) ||
      (reasoningDelta != null && reasoningDelta!.isNotEmpty);
}

class DeepSeekApiException implements Exception {
  DeepSeekApiException(
    this.message, {
    this.statusCode,
    this.isTokenLimit = false,
  });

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
  const UserBalance({required this.isAvailable, required this.balanceInfos});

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
  /// When [webSearch] / [readUrl] is on, uses `deepseek-flash` + server tools
  /// (`deepseek_web_search` / `deepseek_read_url`). With [webSearch] +
  /// [deepThink], the model runs 深度思考搜索. File / vision parts also
  /// require [ApiConstants.modelFlash].
  ///
  /// Pass [prefixAssistant] (partial assistant turn) to continue via DeepSeek
  /// Beta chat-prefix completion. The stream then yields **only the new
  /// suffix** — callers must append to the existing checkpoint. Web-tool
  /// replies cannot use prefix (API 400); omit [prefixAssistant] and resend.
  Stream<ChatStreamChunk> streamChat({
    required String apiKey,
    required List<ChatMessage> messages,
    required bool deepThink,
    bool webSearch = false,
    bool readUrl = false,
    bool enableTitle = false,
    bool safetyCheck = true,
    bool injectUserMetadata = true,
    String userLocation = '',
    Locale locale = const Locale('zh'),
    String? userId,
    ChatMessage? prefixAssistant,
    CancelToken? cancelToken,
  }) async* {
    if (apiKey.trim().isEmpty) {
      throw DeepSeekApiException('请先配置 DeepSeek API Key');
    }

    final usePrefix = prefixAssistant != null &&
        prefixAssistant.isAssistant &&
        (prefixAssistant.content.trim().isNotEmpty ||
            (prefixAssistant.reasoningContent?.trim().isNotEmpty ?? false));

    final hasFiles = messages.any((m) => m.hasAttachments) ||
        (prefixAssistant?.hasAttachments ?? false);
    final useWebTools = (webSearch || readUrl) && !usePrefix;
    final String model;
    if (hasFiles || webSearch || readUrl) {
      model = ApiConstants.modelFlash;
    } else if (deepThink) {
      model = ApiConstants.modelReasoner;
    } else {
      model = ApiConstants.modelChat;
    }

    bool includeInPayload(ChatMessage m) {
      if (m.isSummary) {
        return m.content.trim().isNotEmpty;
      }
      if (m.role == ChatRole.system) return false;
      if (m.status == MessageStatus.error) return false;
      if (m.excludedFromContext) return false;
      return m.content.trim().isNotEmpty ||
          (m.reasoningContent?.trim().isNotEmpty ?? false) ||
          m.hasAttachments ||
          (m.serverToolCalls != null && m.serverToolCalls!.isNotEmpty);
    }

    final payloadMessages = <Map<String, dynamic>>[];
    for (final m in messages.where(includeInPayload)) {
      if (injectUserMetadata && m.isUser) {
        payloadMessages.add(
          UserMetadata.reminderMessage(
            at: m.createdAt,
            locale: locale,
            location: userLocation,
          ),
        );
      }
      payloadMessages.add(m.toApiJson());
    }

    if (usePrefix) {
      payloadMessages.add(prefixAssistant.toApiJson(asPrefix: true));
    }

    final body = <String, dynamic>{
      'model': model,
      'messages': payloadMessages,
      'stream': true,
      'stream_options': {'include_usage': true},
    };

    if (safetyCheck) {
      body['safety_check'] = {'level': 'high'};
    }

    final sanitizedUserId = UserMetadata.sanitizeUserId(userId);
    if (sanitizedUserId != null) {
      body['user_id'] = sanitizedUserId;
    }

    // Native conversation title — only on the first turn (caller-gated).
    // Incompatible with chat-prefix continuation; title is not billed.
    if (enableTitle && !usePrefix) {
      body['title'] = {'enabled': true};
    }

    if (useWebTools) {
      // Official Chat Completions 联网工具：服务端自动搜索 / 阅读链接，客户端无需执行 tool。
      final tools = <Map<String, String>>[
        if (webSearch) {'type': 'deepseek_web_search'},
        if (readUrl) {'type': 'deepseek_read_url'},
      ];
      body['tools'] = tools;
      body['thinking'] = {
        'type': deepThink ? 'enabled' : 'disabled',
      };
    }

    final path = usePrefix
        ? ApiConstants.betaChatCompletionsUrl
        : ApiConstants.chatCompletionsPath;

    Response<ResponseBody> response;
    try {
      response = await _dio.post<ResponseBody>(
        path,
        data: body,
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

    final streamBody = response.data;
    if (streamBody == null) {
      throw DeepSeekApiException('空响应，请稍后重试');
    }

    final buffer = StringBuffer();
    await for (final Uint8List bytes in streamBody.stream) {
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

          TokenUsage? usage;
          final usageRaw = json['usage'];
          if (usageRaw is Map) {
            final parsed =
                TokenUsage.fromApiJson(Map<String, dynamic>.from(usageRaw));
            usage = parsed.copyWith(
              estimatedCostUsd: DeepSeekPricing.costUsdForUsage(parsed),
            );
          }

          final choices = json['choices'] as List<dynamic>?;
          if (choices == null || choices.isEmpty) {
            if (usage != null) {
              yield ChatStreamChunk(usage: usage);
            }
            continue;
          }

          final choice = choices.first as Map<String, dynamic>;
          final delta = choice['delta'] as Map<String, dynamic>? ?? {};
          final finish = choice['finish_reason'] as String?;

          final content = delta['content'] as String?;
          final reasoning = delta['reasoning_content'] as String?;
          final title = delta['title'] as String?;
          final refusal = delta['refusal'] as String? ??
              (choice['message'] is Map
                  ? (choice['message'] as Map)['refusal'] as String?
                  : null);

          SearchActivity? activity;
          List<WebSource>? liveSources;

          final eventRaw = choice['server_tool_event'];
          if (eventRaw is Map) {
            final event = Map<String, dynamic>.from(eventRaw);
            final label = activityLabelFromToolEvent(event);
            if (label != null) {
              final inProgress = event['type']?.toString() == 'call_started';
              activity = SearchActivity(
                label: label,
                queries: queriesFromToolEvent(event),
                inProgress: inProgress,
              );
            }

            if (event['type']?.toString() == 'call_completed') {
              final callRaw = event['call'];
              if (callRaw is Map) {
                final sourcesRaw = callRaw['sources'];
                if (sourcesRaw is List) {
                  liveSources = [
                    for (final item in sourcesRaw)
                      if (item is Map)
                        WebSource.fromJson(Map<String, dynamic>.from(item)),
                  ];
                }
                final page = callRaw['page'];
                if (page is Map) {
                  final pageSource =
                      WebSource.fromJson(Map<String, dynamic>.from(page));
                  liveSources = [
                    ...?liveSources,
                    if (pageSource.url.isNotEmpty) pageSource,
                  ];
                }
              }
            }
          }

          List<Map<String, dynamic>>? toolCalls;
          final rawToolCalls = delta['server_tool_calls'];
          if (rawToolCalls is List) {
            toolCalls = [
              for (final item in rawToolCalls)
                if (item is Map) Map<String, dynamic>.from(item),
            ];
          }

          List<UrlCitation>? citations;
          final rawAnnotations = delta['annotations'];
          if (rawAnnotations is List) {
            citations = [
              for (final item in rawAnnotations)
                if (item is Map)
                  UrlCitation.fromAnnotation(Map<String, dynamic>.from(item)),
            ];
          }

          final finalSources = toolCalls != null
              ? sourcesFromServerToolCalls(toolCalls)
              : liveSources;

          if ((content != null && content.isNotEmpty) ||
              (reasoning != null && reasoning.isNotEmpty) ||
              finish != null ||
              activity != null ||
              (finalSources != null && finalSources.isNotEmpty) ||
              (citations != null && citations.isNotEmpty) ||
              (toolCalls != null && toolCalls.isNotEmpty) ||
              (title != null && title.isNotEmpty) ||
              usage != null ||
              (refusal != null && refusal.isNotEmpty)) {
            yield ChatStreamChunk(
              contentDelta: content,
              reasoningDelta: reasoning,
              finishReason: finish,
              rawError: finish == 'content_filter'
                  ? (refusal?.isNotEmpty == true
                      ? refusal
                      : '内容未通过安全审核')
                  : null,
              searchActivity: activity,
              sources: finalSources,
              citations: citations,
              serverToolCalls: toolCalls,
              title: title,
              usage: usage,
            );
          }
          // Keep reading until [DONE]: title / usage may trail finish_reason.
        } on DeepSeekApiException {
          rethrow;
        } on FormatException {
          // Ignore malformed partial JSON; wait for more bytes.
        }
      }
    }
  }


  Future<String> summarizeTranscript({
    required String apiKey,
    required List<ChatMessage> messages,
    CancelToken? cancelToken,
  }) async {
    if (apiKey.trim().isEmpty) {
      throw DeepSeekApiException('请先配置 DeepSeek API Key');
    }
    if (messages.isEmpty) {
      throw DeepSeekApiException('没有可压缩的消息');
    }

    final transcript = StringBuffer();
    for (final message in messages) {
      if (message.isSummary) {
        transcript.writeln('摘要: ${message.content.trim()}');
        continue;
      }
      final label = message.isUser
          ? '用户'
          : (message.isAssistant ? '助手' : '系统');
      final body = message.content.trim();
      final attachmentNote = message.hasAttachments
          ? ' [附件: ${message.attachments.map((a) => a.name).join(', ')}]'
          : '';
      if (body.isEmpty && attachmentNote.isEmpty) continue;
      transcript.writeln('$label: $body$attachmentNote');
    }

    final text = transcript.toString().trim();
    if (text.isEmpty) {
      throw DeepSeekApiException('没有可压缩的文本内容');
    }

    try {
      final response = await _dio.post<Map<String, dynamic>>(
        ApiConstants.chatCompletionsPath,
        data: {
          'model': ApiConstants.modelChat,
          'stream': false,
          'messages': [
            {
              'role': 'system',
              'content':
                  '你是会话压缩器。把多轮对话压成一段中立摘要，保留：用户目标与约束、已确认的事实/结论/决定、未决问题与待办、关键专有名词/数字/链接。不要续写、不要客套。输出纯文本，200–400 字为宜。',
            },
            {
              'role': 'user',
              'content': '请压缩以下对话：\n\n$text',
            },
          ],
        },
        options: Options(
          headers: {
            'Authorization': 'Bearer $apiKey',
            'Accept': 'application/json',
          },
        ),
        cancelToken: cancelToken,
      );

      final data = response.data;
      final choices = data?['choices'];
      if (choices is! List || choices.isEmpty) {
        throw DeepSeekApiException('摘要生成失败：空响应');
      }
      final choice = choices.first;
      if (choice is! Map) {
        throw DeepSeekApiException('摘要生成失败：响应格式错误');
      }
      final message = choice['message'];
      final content = message is Map ? message['content']?.toString() : null;
      final summary = content?.trim() ?? '';
      if (summary.isEmpty) {
        throw DeepSeekApiException('摘要生成失败：模型返回为空');
      }
      return summary;
    } on DioException catch (e) {
      throw _mapDioException(e);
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
    final tokenLimit =
        status == 400 &&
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
      return DeepSeekApiException('网络连接失败，请检查网络后重试', statusCode: status);
    }

    if (status == 401) {
      return DeepSeekApiException('API Key 无效或已过期，请重新配置', statusCode: status);
    }

    if (status == 400 &&
        (lower.contains('content exists risk') ||
            lower.contains('content_filter') ||
            lower.contains('safety') ||
            lower.contains('moderation'))) {
      return DeepSeekApiException(
        '内容未通过安全审核，请修改后重试',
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
      return DeepSeekApiException('请求过于频繁，请稍后再试', statusCode: status);
    }

    return DeepSeekApiException(
      serverMessage ?? '请求失败（${status ?? e.type.name}），请重试',
      statusCode: status,
      isTokenLimit: tokenLimit,
    );
  }
}
