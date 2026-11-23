import 'package:deepseek_tool/features/chat/models/chat_message.dart';
import 'package:deepseek_tool/features/chat/models/message_tree.dart';
import 'package:flutter_test/flutter_test.dart';

ChatMessage _msg({
  required String id,
  String? parentId,
  ChatRole role = ChatRole.user,
  String? content,
  List<String> covers = const [],
  DateTime? createdAt,
}) {
  return ChatMessage(
    id: id,
    parentId: parentId,
    role: role,
    content: content ?? id,
    createdAt: createdAt ?? DateTime(2024, 1, 1),
    coversMessageIds: covers,
  );
}

void main() {
  test('compressUpTo inserts summary and reparents next node', () {
    final all = [
      _msg(id: 'u1'),
      _msg(id: 'a1', parentId: 'u1', role: ChatRole.assistant),
      _msg(id: 'u2', parentId: 'a1'),
      _msg(id: 'a2', parentId: 'u2', role: ChatRole.assistant),
      _msg(id: 'u3', parentId: 'a2'),
      _msg(id: 'a3', parentId: 'u3', role: ChatRole.assistant),
    ];

    final result = MessageTree.compressUpTo(
      all: all,
      activeLeafId: 'a3',
      endMessageId: 'a2',
      summaryId: 's1',
      summaryContent: '前两轮要点',
      now: DateTime(2024, 2, 1),
    );

    expect(result, isNotNull);
    expect(result!.covered.map((m) => m.id), ['u1', 'a1', 'u2', 'a2']);
    expect(result.summary.isSummary, isTrue);
    expect(result.summary.coversMessageIds, ['u1', 'a1', 'u2', 'a2']);

    final path = MessageTree.pathToLeaf(result.messages, 'a3');
    expect(path.map((m) => m.id), ['s1', 'u3', 'a3']);

    final u3 = MessageTree.byId(result.messages, 'u3')!;
    expect(u3.parentId, 's1');
  });

  test('decompress restores path through covered messages', () {
    final all = [
      _msg(id: 'u1'),
      _msg(id: 'a1', parentId: 'u1', role: ChatRole.assistant),
      _msg(id: 'u2', parentId: 'a1'),
      _msg(id: 'a2', parentId: 'u2', role: ChatRole.assistant),
      _msg(id: 'u3', parentId: 'a2'),
      _msg(id: 'a3', parentId: 'u3', role: ChatRole.assistant),
    ];
    final compressed = MessageTree.compressUpTo(
      all: all,
      activeLeafId: 'a3',
      endMessageId: 'a2',
      summaryId: 's1',
      summaryContent: '摘要',
    )!;

    final restored = MessageTree.decompress(
      all: compressed.messages,
      summaryId: 's1',
      activeLeafId: 'a3',
    )!;

    final path = MessageTree.pathToLeaf(restored.messages, 'a3');
    expect(path.map((m) => m.id), ['u1', 'a1', 'u2', 'a2', 'u3', 'a3']);
    expect(restored.messages.any((m) => m.id == 's1'), isFalse);
  });

  test('canCompressUpTo requires at least two non-summary messages', () {
    final all = [
      _msg(id: 'u1'),
      _msg(id: 'a1', parentId: 'u1', role: ChatRole.assistant),
    ];
    expect(
      MessageTree.canCompressUpTo(
        all: all,
        activeLeafId: 'a1',
        endMessageId: 'u1',
      ),
      isFalse,
    );
    expect(
      MessageTree.canCompressUpTo(
        all: all,
        activeLeafId: 'a1',
        endMessageId: 'a1',
      ),
      isTrue,
    );
  });

  test('visible siblings skip covered originals', () {
    final all = [
      _msg(id: 'u1'),
      _msg(id: 'a1', parentId: 'u1', role: ChatRole.assistant),
      _msg(id: 'u2', parentId: 'a1'),
      _msg(
        id: 's1',
        parentId: null,
        role: ChatRole.system,
        covers: ['u1', 'a1'],
        content: '摘要',
      ),
      _msg(id: 'u2b', parentId: 's1'),
    ];
    // u1 is covered; roots should only expose s1 for visible walk.
    final roots = MessageTree.visibleChildrenOf(all, null);
    expect(roots.map((m) => m.id), ['s1']);
  });

  test('clonePathAsLinear remaps summary covers', () {
    final all = [
      _msg(id: 'u1'),
      _msg(id: 'a1', parentId: 'u1', role: ChatRole.assistant),
      _msg(
        id: 's1',
        parentId: null,
        role: ChatRole.system,
        covers: ['u1', 'a1'],
        content: '摘要',
      ),
      _msg(id: 'u2', parentId: 's1'),
    ];
    // Simulate compressed path: s1 → u2
    final path = MessageTree.pathToLeaf(all, 'u2');
    var i = 0;
    final cloned = MessageTree.clonePathAsLinear(
      path,
      newId: () => 'n${++i}',
      all: all,
    );

    final summary = cloned.firstWhere((m) => m.isSummary);
    expect(summary.coversMessageIds, hasLength(2));
    expect(
      cloned.map((m) => m.id).toSet().containsAll(summary.coversMessageIds),
      isTrue,
    );
  });
}
