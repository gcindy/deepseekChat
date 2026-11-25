import '../../../core/constants/api_constants.dart';
import 'chat_message.dart';
import 'chat_session.dart';

/// How the sidebar lists conversations.
enum SessionSortMode {
  /// Newest activity first, with Today / Yesterday sections.
  time,

  /// Alphabetical by title (pinned still first).
  name,

  /// Grouped by the model used on the latest assistant turn.
  model;

  static SessionSortMode fromStorage(String? raw) {
    return switch (raw) {
      'name' => SessionSortMode.name,
      'model' => SessionSortMode.model,
      _ => SessionSortMode.time,
    };
  }

  // Avoid `Enum.name` — this enum declares a value also called `name`.
  String get storageValue => switch (this) {
        SessionSortMode.time => 'time',
        SessionSortMode.name => 'name',
        SessionSortMode.model => 'model',
      };

  String get label => switch (this) {
        SessionSortMode.time => '按时间',
        SessionSortMode.name => '按名称',
        SessionSortMode.model => '按模型',
      };
}

/// Model id inferred from the latest assistant turn on the active branch.
///
/// Mirrors [DeepSeekApi] / [Pricing] selection: Flash for files or web tools,
/// Reasoner for deep think, otherwise Chat. Empty sessions return null.
String? sessionPrimaryModel(ChatSession session) {
  final messages = session.visibleMessages;
  for (var i = messages.length - 1; i >= 0; i--) {
    final message = messages[i];
    if (!message.isAssistant || message.isSummary) continue;

    ChatMessage? user;
    for (var j = i - 1; j >= 0; j--) {
      if (messages[j].isUser) {
        user = messages[j];
        break;
      }
    }

    final hasFiles = user?.attachments.any((a) => a.canSend) ?? false;
    if (hasFiles || message.webSearch || message.readUrl) {
      return ApiConstants.modelFlash;
    }
    if (message.deepThink) return ApiConstants.modelReasoner;
    return ApiConstants.modelChat;
  }
  return null;
}

String sessionModelLabel(ChatSession session) {
  return switch (sessionPrimaryModel(session)) {
    ApiConstants.modelFlash => 'Flash',
    ApiConstants.modelReasoner => '深度思考',
    ApiConstants.modelChat => 'Chat',
    _ => '未对话',
  };
}

int _modelRank(String? model) {
  return switch (model) {
    ApiConstants.modelFlash => 0,
    ApiConstants.modelReasoner => 1,
    ApiConstants.modelChat => 2,
    _ => 3,
  };
}

/// Sort for sidebar display. Pinned sessions always come first.
List<ChatSession> sortSessionsForDisplay(
  List<ChatSession> sessions,
  SessionSortMode mode,
) {
  final sorted = [...sessions];
  sorted.sort((a, b) {
    if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
    switch (mode) {
      case SessionSortMode.time:
        return b.updatedAt.compareTo(a.updatedAt);
      case SessionSortMode.name:
        final byTitle =
            a.title.toLowerCase().compareTo(b.title.toLowerCase());
        if (byTitle != 0) return byTitle;
        return b.updatedAt.compareTo(a.updatedAt);
      case SessionSortMode.model:
        final byModel = _modelRank(sessionPrimaryModel(a))
            .compareTo(_modelRank(sessionPrimaryModel(b)));
        if (byModel != 0) return byModel;
        final byLabel =
            sessionModelLabel(a).compareTo(sessionModelLabel(b));
        if (byLabel != 0) return byLabel;
        return b.updatedAt.compareTo(a.updatedAt);
    }
  });
  return sorted;
}

/// Sectioned ungrouped list for the sidebar.
List<({String label, List<ChatSession> sessions})> sectionSessions(
  List<ChatSession> sessions,
  SessionSortMode mode,
) {
  final sorted = sortSessionsForDisplay(sessions, mode);
  switch (mode) {
    case SessionSortMode.time:
      return _sectionByTime(sorted);
    case SessionSortMode.name:
      return _sectionByName(sorted);
    case SessionSortMode.model:
      return _sectionByModel(sorted);
  }
}

List<({String label, List<ChatSession> sessions})> _sectionByName(
  List<ChatSession> sessions,
) {
  final pinned = <ChatSession>[];
  final rest = <ChatSession>[];
  for (final session in sessions) {
    if (session.pinned) {
      pinned.add(session);
    } else {
      rest.add(session);
    }
  }
  return [
    if (pinned.isNotEmpty) (label: '置顶', sessions: pinned),
    // Empty label → sidebar skips the subheading under「历史会话」.
    if (rest.isNotEmpty) (label: '', sessions: rest),
  ];
}

List<({String label, List<ChatSession> sessions})> _sectionByTime(
  List<ChatSession> sessions,
) {
  final now = DateTime.now();
  final todayStart = DateTime(now.year, now.month, now.day);
  final yesterdayStart = todayStart.subtract(const Duration(days: 1));
  final weekStart = todayStart.subtract(const Duration(days: 7));

  final pinned = <ChatSession>[];
  final today = <ChatSession>[];
  final yesterday = <ChatSession>[];
  final week = <ChatSession>[];
  final older = <ChatSession>[];

  for (final session in sessions) {
    if (session.pinned) {
      pinned.add(session);
      continue;
    }
    final t = session.updatedAt;
    if (!t.isBefore(todayStart)) {
      today.add(session);
    } else if (!t.isBefore(yesterdayStart)) {
      yesterday.add(session);
    } else if (!t.isBefore(weekStart)) {
      week.add(session);
    } else {
      older.add(session);
    }
  }

  return [
    if (pinned.isNotEmpty) (label: '置顶', sessions: pinned),
    if (today.isNotEmpty) (label: '今天', sessions: today),
    if (yesterday.isNotEmpty) (label: '昨天', sessions: yesterday),
    if (week.isNotEmpty) (label: '7天内', sessions: week),
    if (older.isNotEmpty) (label: '更早', sessions: older),
  ];
}

List<({String label, List<ChatSession> sessions})> _sectionByModel(
  List<ChatSession> sessions,
) {
  final pinned = <ChatSession>[];
  final buckets = <String, List<ChatSession>>{
    'Flash': [],
    '深度思考': [],
    'Chat': [],
    '未对话': [],
  };

  for (final session in sessions) {
    if (session.pinned) {
      pinned.add(session);
      continue;
    }
    buckets[sessionModelLabel(session)]!.add(session);
  }

  return [
    if (pinned.isNotEmpty) (label: '置顶', sessions: pinned),
    for (final entry in buckets.entries)
      if (entry.value.isNotEmpty) (label: entry.key, sessions: entry.value),
  ];
}
