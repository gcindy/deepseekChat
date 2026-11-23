import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../chat/providers/settings_provider.dart';
import '../../chat/services/deepseek_api.dart';
import '../services/tts_service.dart';

class TtsUiState {
  const TtsUiState({
    this.playingMessageId,
    this.state = TtsPlaybackState.idle,
    this.errorMessage,
  });

  final String? playingMessageId;
  final TtsPlaybackState state;
  final String? errorMessage;

  bool isLoading(String messageId) =>
      playingMessageId == messageId && state == TtsPlaybackState.loading;

  bool isPlaying(String messageId) =>
      playingMessageId == messageId && state == TtsPlaybackState.playing;

  bool isActive(String messageId) => isLoading(messageId) || isPlaying(messageId);

  TtsUiState copyWith({
    String? playingMessageId,
    TtsPlaybackState? state,
    String? errorMessage,
    bool clearMessage = false,
    bool clearError = false,
  }) {
    return TtsUiState(
      playingMessageId:
          clearMessage ? null : (playingMessageId ?? this.playingMessageId),
      state: state ?? this.state,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

class TtsNotifier extends Notifier<TtsUiState> {
  StreamSubscription<TtsPlaybackSnapshot>? _sub;

  @override
  TtsUiState build() {
    final service = ref.watch(ttsServiceProvider);
    _sub?.cancel();
    _sub = service.snapshots.listen((snap) {
      state = state.copyWith(
        playingMessageId: snap.messageId,
        state: snap.state,
        clearMessage: snap.messageId == null,
        clearError: snap.state != TtsPlaybackState.idle,
      );
    });
    ref.onDispose(() {
      _sub?.cancel();
    });
    return const TtsUiState();
  }

  Future<void> toggle(String messageId, String text) async {
    final apiKey = ref.read(settingsProvider).resolvedApiKey;
    state = state.copyWith(clearError: true);
    try {
      await ref.read(ttsServiceProvider).toggleSpeak(
            apiKey: apiKey,
            messageId: messageId,
            text: text,
          );
    } on DeepSeekApiException catch (e) {
      state = state.copyWith(errorMessage: e.message);
    } catch (e) {
      state = state.copyWith(errorMessage: '朗读失败：$e');
    }
  }

  Future<void> stop() => ref.read(ttsServiceProvider).stop();
}

final ttsProvider = NotifierProvider<TtsNotifier, TtsUiState>(TtsNotifier.new);
