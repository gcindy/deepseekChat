import '../../../core/storage/hive_storage.dart';
import '../models/chat_message.dart';
import '../models/chat_session.dart';

/// Local Hive persistence for chat sessions.
///
/// Data lives in the app sandbox and is cleared only when the app is
/// uninstalled (or the user clears app data).
abstract final class SessionRepository {
  static ({List<ChatSession> sessions, String? activeSessionId}) load() {
    final raw = HiveStorage.sessions.get(HiveStorage.sessionsListKey);
    final activeId =
        HiveStorage.sessions.get(HiveStorage.activeSessionIdKey) as String?;

    if (raw is! List || raw.isEmpty) {
      return (sessions: const [], activeSessionId: null);
    }

    final sessions = <ChatSession>[];
    for (final item in raw) {
      if (item is! Map) continue;
      try {
        sessions.add(
          _normalizeSession(
            ChatSession.fromJson(Map<String, dynamic>.from(item)),
          ),
        );
      } catch (_) {
        // Skip corrupt entries rather than wiping the whole cache.
      }
    }

    final resolvedActive = sessions.any((s) => s.id == activeId)
        ? activeId
        : (sessions.isEmpty ? null : sessions.first.id);

    return (sessions: sessions, activeSessionId: resolvedActive);
  }

  static Future<void> save({
    required List<ChatSession> sessions,
    required String? activeSessionId,
  }) async {
    final payload = sessions.map((s) => s.toJson()).toList();
    await HiveStorage.sessions.put(HiveStorage.sessionsListKey, payload);
    if (activeSessionId == null) {
      await HiveStorage.sessions.delete(HiveStorage.activeSessionIdKey);
    } else {
      await HiveStorage.sessions.put(
        HiveStorage.activeSessionIdKey,
        activeSessionId,
      );
    }
  }

  /// Interrupted streams should not stay "streaming" after relaunch.
  static ChatSession _normalizeSession(ChatSession session) {
    final messages = session.messages.map((m) {
      if (m.status != MessageStatus.streaming &&
          m.status != MessageStatus.pending) {
        return m;
      }
      return m.copyWith(
        status: MessageStatus.cancelled,
        clearError: true,
      );
    }).toList();

    return session.copyWith(messages: messages);
  }
}
