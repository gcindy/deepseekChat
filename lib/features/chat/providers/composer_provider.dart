import 'package:flutter_riverpod/flutter_riverpod.dart';

class ComposerState {
  const ComposerState({
    this.text = '',
    this.deepThinkEnabled = false,
    this.webSearchEnabled = false,
  });

  final String text;
  final bool deepThinkEnabled;
  final bool webSearchEnabled;

  bool get hasText => text.trim().isNotEmpty;

  /// Text-only readiness; attachments are gated in [AttachmentState].
  bool get canSend => hasText;

  ComposerState copyWith({
    String? text,
    bool? deepThinkEnabled,
    bool? webSearchEnabled,
  }) {
    return ComposerState(
      text: text ?? this.text,
      deepThinkEnabled: deepThinkEnabled ?? this.deepThinkEnabled,
      webSearchEnabled: webSearchEnabled ?? this.webSearchEnabled,
    );
  }
}

class ComposerNotifier extends Notifier<ComposerState> {
  @override
  ComposerState build() => const ComposerState();

  void setText(String value) {
    state = state.copyWith(text: value);
  }

  void toggleDeepThink() {
    state = state.copyWith(deepThinkEnabled: !state.deepThinkEnabled);
  }

  void toggleWebSearch() {
    state = state.copyWith(webSearchEnabled: !state.webSearchEnabled);
  }

  void clear() {
    state = state.copyWith(text: '');
  }
}

final composerProvider =
    NotifierProvider<ComposerNotifier, ComposerState>(ComposerNotifier.new);
