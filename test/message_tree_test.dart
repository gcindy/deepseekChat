import 'package:deepseek_tool/features/chat/models/chat_message.dart';
import 'package:deepseek_tool/features/chat/models/message_tree.dart';
import 'package:flutter_test/flutter_test.dart';

ChatMessage _msg({
  required String id,
  String? parentId,
  ChatRole role = ChatRole.user,
  DateTime? createdAt,
}) {
  return ChatMessage(
    id: id,
    parentId: parentId,
    role: role,
    content: id,
    createdAt: createdAt ?? DateTime(2024, 1, 1),
  );
}

void main() {
  test('linkLinear assigns parent chain', () {
    final linked = MessageTree.linkLinear([
      _msg(id: 'a'),
      _msg(id: 'b'),
      _msg(id: 'c'),
    ]);
    expect(linked[0].parentId, isNull);
    expect(linked[1].parentId, 'a');
    expect(linked[2].parentId, 'b');
  });

  test('path and sibling switch', () {
    final all = [
      _msg(id: 'u1'),
      _msg(id: 'a1', parentId: 'u1', role: ChatRole.assistant),
      _msg(
        id: 'a2',
        parentId: 'u1',
        role: ChatRole.assistant,
        createdAt: DateTime(2024, 1, 2),
      ),
      _msg(id: 'u2', parentId: 'a2'),
      _msg(id: 'a3', parentId: 'u2', role: ChatRole.assistant),
    ];

    final path = MessageTree.pathToLeaf(all, 'a3');
    expect(path.map((m) => m.id), ['u1', 'a2', 'u2', 'a3']);

    final leaf = MessageTree.switchSiblingLeaf(
      all: all,
      messageId: 'a2',
      delta: -1,
    );
    expect(leaf, 'a1');

    final pos = MessageTree.siblingPosition(all, all[2]);
    expect(pos.index, 1);
    expect(pos.total, 2);
  });

  test('clonePathAsLinear remaps ids', () {
    final path = [
      _msg(id: 'u1'),
      _msg(id: 'a1', parentId: 'u1', role: ChatRole.assistant),
    ];
    var i = 0;
    final cloned = MessageTree.clonePathAsLinear(
      path,
      newId: () => 'n${++i}',
    );
    expect(cloned.map((m) => m.id), ['n1', 'n2']);
    expect(cloned[0].parentId, isNull);
    expect(cloned[1].parentId, 'n1');
  });
}
