import '../../../core/storage/hive_storage.dart';
import '../models/chat_group.dart';
import '../models/chat_message.dart';
import '../models/chat_session.dart';
import '../models/message_tree.dart';

/// Local Hive persistence for chat sessions and folders.
///
/// Data lives in the app sandbox and is cleared only when the app is
/// uninstalled (or the user clears app data).
abstract final class SessionRepository {
  static ({
    List<ChatSession> sessions,
    List<ChatGroup> groups,
    String? activeSessionId,
  }) load() {
    final raw = HiveStorage.sessions.get(HiveStorage.sessionsListKey);
    final groupsRaw = HiveStorage.sessions.get(HiveStorage.groupsListKey);
    final activeId =
        HiveStorage.sessions.get(HiveStorage.activeSessionIdKey) as String?;

    final groups = <ChatGroup>[];
    if (groupsRaw is List) {
      for (final item in groupsRaw) {
        if (item is! Map) continue;
        try {
          groups.add(ChatGroup.fromJson(Map<String, dynamic>.from(item)));
        } catch (_) {
          // Skip corrupt entries.
        }
      }
      groups.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    }

    if (raw is! List || raw.isEmpty) {
      return (sessions: const [], groups: groups, activeSessionId: null);
    }

    final groupIds = groups.map((g) => g.id).toSet();
    final sessions = <ChatSession>[];
    for (final item in raw) {
      if (item is! Map) continue;
      try {
        var session = _normalizeSession(
          ChatSession.fromJson(Map<String, dynamic>.from(item)),
        );
        // Drop stale group refs if the folder was removed outside the app.
        if (session.groupId != null && !groupIds.contains(session.groupId)) {
          session = session.copyWith(clearGroup: true);
        }
        sessions.add(session);
      } catch (_) {
        // Skip corrupt entries rather than wiping the whole cache.
      }
    }

    final resolvedActive = sessions.any((s) => s.id == activeId)
        ? activeId
        : (sessions.isEmpty ? null : sessions.first.id);

    return (
      sessions: sessions,
      groups: groups,
      activeSessionId: resolvedActive,
    );
  }

  static Future<void> save({
    required List<ChatSession> sessions,
    required List<ChatGroup> groups,
    required String? activeSessionId,
  }) async {
    final payload = sessions.map((s) => s.toJson()).toList();
    final groupsPayload = groups.map((g) => g.toJson()).toList();
    await HiveStorage.sessions.put(HiveStorage.sessionsListKey, payload);
    await HiveStorage.sessions.put(HiveStorage.groupsListKey, groupsPayload);
    if (activeSessionId == null) {
      await HiveStorage.sessions.delete(HiveStorage.activeSessionIdKey);
    } else {
      await HiveStorage.sessions.put(
        HiveStorage.activeSessionIdKey,
        activeSessionId,
      );
    }
  }

  /// Keep interrupted streams as [MessageStatus.streaming] so relaunch can
  /// resume via chat-prefix continuation. Only normalize orphan `pending`.
  static ChatSession _normalizeSession(ChatSession session) {
    final messages = session.messages.map((m) {
      if (m.status != MessageStatus.pending) return m;
      // Pending without an in-flight request → treat as resumable stream.
      return m.copyWith(status: MessageStatus.streaming, clearError: true);
    }).toList();

    final leaf = MessageTree.resolveLeafId(messages, session.activeLeafId);
    return session.copyWith(messages: messages, activeLeafId: leaf);
  }
}
