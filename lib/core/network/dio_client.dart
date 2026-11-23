import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../constants/api_constants.dart';
import '../../features/chat/services/deepseek_api.dart';

/// Shared Dio instance for DeepSeek API calls.
final dioProvider = Provider<Dio>((ref) {
  final dio = Dio(
    BaseOptions(
      baseUrl: ApiConstants.baseUrl,
      connectTimeout: const Duration(seconds: 30),
      // Streaming calls override receiveTimeout per-request.
      receiveTimeout: const Duration(seconds: 60),
      headers: const {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      },
    ),
  );

  dio.interceptors.add(
    LogInterceptor(
      requestBody: false,
      responseBody: false,
      error: true,
    ),
  );

  return dio;
});

final deepSeekApiProvider = Provider<DeepSeekApi>((ref) {
  return DeepSeekApi(ref.watch(dioProvider));
});
