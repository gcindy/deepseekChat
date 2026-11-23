import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../../../core/constants/api_constants.dart';
import '../../../core/network/dio_client.dart';
import '../../chat/services/deepseek_api.dart';

enum TtsPlaybackState { idle, loading, playing }

/// DeepSeek TTS + local playback with barge-in support.
class TtsService {
  TtsService(this._dio) {
    _player.playerStateStream.listen((state) {
      if (state.processingState == ProcessingState.completed) {
        unawaited(_deleteCurrentFile());
        _setIdle();
      }
    });
  }

  final Dio _dio;
  final AudioPlayer _player = AudioPlayer();
  final _uuid = const Uuid();

  CancelToken? _cancelToken;
  String? _playingMessageId;
  File? _currentFile;
  TtsPlaybackState _state = TtsPlaybackState.idle;
  final _stateController = StreamController<TtsPlaybackSnapshot>.broadcast();

  Stream<TtsPlaybackSnapshot> get snapshots => _stateController.stream;

  TtsPlaybackSnapshot get current =>
      TtsPlaybackSnapshot(state: _state, messageId: _playingMessageId);

  /// Play [text] for [messageId]. Re-tapping the same message barges in (stop).
  Future<void> toggleSpeak({
    required String apiKey,
    required String messageId,
    required String text,
  }) async {
    if (_playingMessageId == messageId &&
        (_state == TtsPlaybackState.playing ||
            _state == TtsPlaybackState.loading)) {
      await stop();
      return;
    }

    await stop();
    await speak(apiKey: apiKey, messageId: messageId, text: text);
  }

  Future<void> speak({
    required String apiKey,
    required String messageId,
    required String text,
  }) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      throw DeepSeekApiException('没有可朗读的文本');
    }
    if (apiKey.trim().isEmpty) {
      throw DeepSeekApiException('请先配置 DeepSeek API Key');
    }

    _playingMessageId = messageId;
    _setState(TtsPlaybackState.loading, messageId);
    _cancelToken = CancelToken();

    File? tempFile;
    try {
      final bytes = await _synthesize(
        apiKey: apiKey,
        text: trimmed,
        cancelToken: _cancelToken,
      );

      // Barge-in may have happened while downloading.
      if (_cancelToken?.isCancelled == true || _playingMessageId != messageId) {
        return;
      }

      // macOS sandbox cache dir may be missing after system cleanup;
      // recording_service already creates it — TTS must do the same.
      final dir = await getTemporaryDirectory();
      await dir.create(recursive: true);
      tempFile = File(p.join(dir.path, 'tts_${_uuid.v4()}.wav'));
      await tempFile.writeAsBytes(bytes, flush: true);
      if (!await tempFile.exists()) {
        throw DeepSeekApiException('朗读音频写入失败，请重试');
      }

      await _deleteCurrentFile();
      _currentFile = tempFile;
      tempFile = null; // ownership transferred; cleanup via _currentFile

      await _player.setFilePath(_currentFile!.path);
      _setState(TtsPlaybackState.playing, messageId);
      await _player.play();
    } on DioException catch (e) {
      if (CancelToken.isCancel(e) || e.type == DioExceptionType.cancel) {
        await _deleteFile(tempFile);
        _setIdle();
        return;
      }
      await _deleteFile(tempFile);
      await _deleteCurrentFile();
      _setIdle();
      throw _mapError(e);
    } catch (e) {
      // stop()/barge-in may delete the wav while setFilePath/play is in flight.
      final bargedIn = _playingMessageId != messageId;
      await _deleteFile(tempFile);
      await _deleteCurrentFile();
      _setIdle();
      if (bargedIn) return;
      rethrow;
    } finally {
      _cancelToken = null;
    }
  }

  /// Immediate barge-in: cancel download + stop audio.
  Future<void> stop() async {
    _cancelToken?.cancel('barge_in');
    _cancelToken = null;
    try {
      await _player.stop();
    } catch (_) {}
    await _deleteCurrentFile();
    _setIdle();
  }

  Future<void> _deleteCurrentFile() async {
    final file = _currentFile;
    _currentFile = null;
    await _deleteFile(file);
  }

  Future<void> _deleteFile(File? file) async {
    if (file == null) return;
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }

  Future<List<int>> _synthesize({
    required String apiKey,
    required String text,
    CancelToken? cancelToken,
  }) async {
    final response = await _dio.post<List<int>>(
      ApiConstants.ttsPath,
      data: {
        'text': text,
        'voice_id': ApiConstants.ttsVoiceId,
        'format': 'wav',
        'filter_markdown': true,
      },
      options: Options(
        responseType: ResponseType.bytes,
        headers: {
          'Authorization': 'Bearer $apiKey',
          'Content-Type': 'application/json',
          'Accept': 'audio/wav, application/octet-stream, */*',
        },
        // Synthesis can take a while for long answers.
        receiveTimeout: const Duration(minutes: 3),
        sendTimeout: const Duration(seconds: 30),
      ),
      cancelToken: cancelToken,
    );

    final data = response.data;
    if (data == null || data.isEmpty) {
      throw DeepSeekApiException('TTS 返回空音频');
    }
    return data;
  }

  DeepSeekApiException _mapError(DioException e) {
    final status = e.response?.statusCode;
    if (e.type == DioExceptionType.connectionError ||
        e.type == DioExceptionType.connectionTimeout) {
      return DeepSeekApiException('网络连接失败，朗读中断');
    }
    if (status == 400) {
      return DeepSeekApiException('文本无法朗读（可能触发内容审核）', statusCode: status);
    }
    if (status == 429) {
      return DeepSeekApiException('朗读请求过于频繁，请稍后再试', statusCode: status);
    }
    if (status == 503 || status == 504) {
      return DeepSeekApiException('语音合成服务繁忙，请稍后重试', statusCode: status);
    }
    return DeepSeekApiException(
      '朗读失败（${status ?? e.type.name}）',
      statusCode: status,
    );
  }

  void _setIdle() {
    _playingMessageId = null;
    _setState(TtsPlaybackState.idle, null);
  }

  void _setState(TtsPlaybackState state, String? messageId) {
    _state = state;
    _playingMessageId = messageId;
    _stateController.add(
      TtsPlaybackSnapshot(state: state, messageId: messageId),
    );
  }

  Future<void> dispose() async {
    await stop();
    await _deleteCurrentFile();
    await _player.dispose();
    await _stateController.close();
  }
}

class TtsPlaybackSnapshot {
  const TtsPlaybackSnapshot({required this.state, required this.messageId});

  final TtsPlaybackState state;
  final String? messageId;

  bool get isIdle => state == TtsPlaybackState.idle;
  bool isActiveFor(String id) =>
      messageId == id &&
      (state == TtsPlaybackState.playing || state == TtsPlaybackState.loading);
}

final ttsServiceProvider = Provider<TtsService>((ref) {
  final service = TtsService(ref.watch(dioProvider));
  ref.onDispose(() {
    unawaited(service.dispose());
  });
  return service;
});
