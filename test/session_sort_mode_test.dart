import 'package:deepseek_tool/core/constants/api_constants.dart';
import 'package:deepseek_tool/features/chat/models/chat_message.dart';
import 'package:deepseek_tool/features/chat/models/chat_session.dart';
import 'package:deepseek_tool/features/chat/models/session_sort_mode.dart';
import 'package:flutter_test/flutter_test.dart';

ChatSession _session({
  required String id,
  required String title,
  required DateTime updatedAt,
  bool pinned = false,
  List<ChatMessage> messages = const [],
}) {
  return ChatSession(
    id: id,
    title: title,
    createdAt: updatedAt,
    updatedAt: updatedAt,
    pinned: pinned,
    messages: messages,
    activeLeafId: messages.isEmpty ? null : messages.last.id,
  );
}

ChatMessage _assistant({
  required String id,
  String? parentId,
  bool deepThink = false,
  bool webSearch = false,
}) {
  return ChatMessage(
    id: id,
    parentId: parentId,
    role: ChatRole.assistant,
    content: 'hi',
    createdAt: DateTime(2024, 1, 1),
    deepThink: deepThink,
    webSearch: webSearch,
  );
}

void main() {
  final t1 = DateTime(2024, 6, 1, 12);
  final t2 = DateTime(2024, 6, 2, 12);
  final t3 = DateTime(2024, 6, 3, 12);

  test('sort by name keeps pinned first then alphabetical', () {
    final sessions = [
      _session(id: 'b', title: 'Banana', updatedAt: t1),
      _session(id: 'a', title: 'Apple', updatedAt: t2),
      _session(id: 'c', title: 'Cherry', updatedAt: t3, pinned: true),
    ];
    final sorted = sortSessionsForDisplay(sessions, SessionSortMode.name);
    expect(sorted.map((s) => s.id).toList(), ['c', 'a', 'b']);
  });

  test('sort by time is newest first with pinned first', () {
    final sessions = [
      _session(id: 'old', title: 'Old', updatedAt: t1),
      _session(id: 'new', title: 'New', updatedAt: t3),
      _session(id: 'pin', title: 'Pin', updatedAt: t2, pinned: true),
    ];
    final sorted = sortSessionsForDisplay(sessions, SessionSortMode.time);
    expect(sorted.map((s) => s.id).toList(), ['pin', 'new', 'old']);
  });

  test('model inference and section labels', () {
    final reasoner = _session(
      id: 'r',
      title: 'R',
      updatedAt: t1,
      messages: [
        ChatMessage(
          id: 'u1',
          role: ChatRole.user,
          content: 'q',
          createdAt: t1,
        ),
        _assistant(id: 'a1', parentId: 'u1', deepThink: true),
      ],
    );
    final chat = _session(
      id: 'c',
      title: 'C',
      updatedAt: t2,
      messages: [
        ChatMessage(
          id: 'u2',
          role: ChatRole.user,
          content: 'q',
          createdAt: t2,
        ),
        _assistant(id: 'a2', parentId: 'u2'),
      ],
    );
    final flash = _session(
      id: 'f',
      title: 'F',
      updatedAt: t3,
      messages: [
        ChatMessage(
          id: 'u3',
          role: ChatRole.user,
          content: 'q',
          createdAt: t3,
        ),
        _assistant(id: 'a3', parentId: 'u3', webSearch: true),
      ],
    );

    expect(sessionPrimaryModel(reasoner), ApiConstants.modelReasoner);
    expect(sessionPrimaryModel(chat), ApiConstants.modelChat);
    expect(sessionPrimaryModel(flash), ApiConstants.modelFlash);

    final sections = sectionSessions(
      [chat, reasoner, flash],
      SessionSortMode.model,
    );
    expect(sections.map((s) => s.label).toList(), ['Flash', '深度思考', 'Chat']);
    expect(sections[0].sessions.single.id, 'f');
  });
}
