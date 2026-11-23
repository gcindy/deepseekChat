import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/api_constants.dart';
import '../../../core/network/dio_client.dart';
import '../../chat/services/deepseek_api.dart';

class AsrResult {
  const AsrResult({
    required this.text,
    required this.durationMs,
    this.requestId,
  });

  final String text;
  final int durationMs;
  final String? requestId;
}

/// DeepSeek Speech-to-Text: `POST /v1/tools/asr`
class AsrService {
  AsrService(this._dio);

  final Dio _dio;

  Future<AsrResult> transcribe({
    required String apiKey,
    required String filePath,
    CancelToken? cancelToken,
  }) async {
    if (apiKey.trim().isEmpty) {
      throw DeepSeekApiException('请先配置 DeepSeek API Key');
    }

    final file = File(filePath);
    if (!await file.exists()) {
      throw DeepSeekApiException('录音文件不存在');
    }

    final size = await file.length();
    if (size <= 0) {
      throw DeepSeekApiException('录音为空，请重试');
    }
    if (size > 8 * 1024 * 1024) {
      throw DeepSeekApiException('录音超过 8 MiB 限制');
    }

    final form = FormData.fromMap({
      'file': await MultipartFile.fromFile(
        filePath,
        filename: 'speech.wav',
      ),
    });

    try {
      final response = await _dio.post<Map<String, dynamic>>(
        ApiConstants.asrPath,
        data: form,
        options: Options(
          headers: {
            'Authorization': 'Bearer $apiKey',
            'Accept': 'application/json',
          },
          sendTimeout: const Duration(minutes: 2),
          receiveTimeout: const Duration(minutes: 2),
          contentType: 'multipart/form-data',
        ),
        cancelToken: cancelToken,
      );

      final data = response.data;
      if (data == null) {
        throw DeepSeekApiException('ASR 返回为空');
      }

      final text = (data['text'] as String? ?? '').trim();
      if (text.isEmpty) {
        throw DeepSeekApiException('未识别到有效语音，请重试');
      }

      return AsrResult(
        text: text,
        durationMs: data['duration_ms'] as int? ?? 0,
        requestId: data['request_id'] as String?,
      );
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel) rethrow;
      throw _mapError(e);
    }
  }

  DeepSeekApiException _mapError(DioException e) {
    final status = e.response?.statusCode;
    final data = e.response?.data;
    String? serverMessage;
    if (data is Map) {
      final err = data['error'];
      if (err is Map) {
        serverMessage = err['message']?.toString();
      } else if (data['message'] != null) {
        serverMessage = data['message'].toString();
      }
    }

    if (e.type == DioExceptionType.connectionError ||
        e.type == DioExceptionType.connectionTimeout) {
      return DeepSeekApiException('网络连接失败，语音识别中断');
    }

    if (status == 400) {
      return DeepSeekApiException(
        serverMessage ?? '音频格式不支持，请使用 WAV/Opus 重试',
        statusCode: status,
      );
    }
    if (status == 413) {
      return DeepSeekApiException('录音文件过大（上限 8 MiB）', statusCode: status);
    }
    if (status == 429) {
      return DeepSeekApiException('识别请求过于频繁，请稍后再试', statusCode: status);
    }
    if (status == 503 || status == 504) {
      return DeepSeekApiException('语音识别服务繁忙，请稍后重试', statusCode: status);
    }

    return DeepSeekApiException(
      serverMessage ?? '语音识别失败（${status ?? e.type.name}）',
      statusCode: status,
    );
  }
}

final asrServiceProvider = Provider<AsrService>((ref) {
  return AsrService(ref.watch(dioProvider));
});
