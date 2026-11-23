import '../models/chat_message.dart';

/// How to recover an interrupted assistant stream.
enum StreamResumeMode {
  /// No partial tokens — send the original turn again.
  fresh,

  /// Beta chat-prefix continuation (appends only the new suffix).
  prefixContinue,

  /// Web-tool replies cannot be prefixed — resend the turn from scratch.
  restartSameTurn,
}

/// Pure helpers for stream checkpoint / resume decisions.
abstract final class StreamResume {
  static bool hasPartialOutput(ChatMessage message) {
    return message.content.trim().isNotEmpty ||
        (message.reasoningContent?.trim().isNotEmpty ?? false);
  }

  /// Pick the recovery mode for an interrupted [assistant] message.
  ///
  /// DeepSeek docs: replies that already used `deepseek_web_search` /
  /// `deepseek_read_url` cannot use `prefix: true` (returns 400) — resend.
  static StreamResumeMode modeFor(ChatMessage assistant) {
    if (!assistant.isAssistant) return StreamResumeMode.fresh;
    if (!hasPartialOutput(assistant)) return StreamResumeMode.fresh;

    final usedWebTools = assistant.webSearch ||
        assistant.readUrl ||
        (assistant.serverToolCalls != null &&
            assistant.serverToolCalls!.isNotEmpty) ||
        assistant.sources.isNotEmpty;
    if (usedWebTools) return StreamResumeMode.restartSameTurn;

    return StreamResumeMode.prefixContinue;
  }

  /// Find the active-branch assistant that still needs generation.
  static ChatMessage? findResumableAssistant(List<ChatMessage> visiblePath) {
    for (var i = visiblePath.length - 1; i >= 0; i--) {
      final m = visiblePath[i];
      if (m.isAssistant && m.status == MessageStatus.streaming) {
        return m;
      }
    }
    return null;
  }
}
