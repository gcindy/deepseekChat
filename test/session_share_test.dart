import 'package:deepseek_tool/features/chat/models/chat_attachment.dart';
import 'package:deepseek_tool/features/chat/models/chat_message.dart';
import 'package:deepseek_tool/features/chat/models/chat_session.dart';
import 'package:deepseek_tool/features/chat/services/session_share.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('toMarkdown exports visible branch as markdown', () {
    final session = ChatSession(
      id: 's1',
      title: '测试会话',
      createdAt: DateTime(2024, 1, 1),
      updatedAt: DateTime(2024, 1, 2),
      activeLeafId: 'a1',
      messages: [
        ChatMessage(
          id: 'u1',
          role: ChatRole.user,
          content: '你好',
          createdAt: DateTime(2024, 1, 1),
          attachments: const [
            ChatAttachment(
              id: 'f1',
              name: 'note.pdf',
              path: '',
              mimeType: 'application/pdf',
              sizeBytes: 10,
              kind: AttachmentKind.document,
            ),
          ],
        ),
        ChatMessage(
          id: 'a1',
          parentId: 'u1',
          role: ChatRole.assistant,
          content: '你好！',
          createdAt: DateTime(2024, 1, 1, 0, 1),
        ),
        // Alternate branch — should not appear.
        ChatMessage(
          id: 'a2',
          parentId: 'u1',
          role: ChatRole.assistant,
          content: '另一条分支',
          createdAt: DateTime(2024, 1, 1, 0, 2),
        ),
      ],
    );

    final md = SessionShare.toMarkdown(session);
    expect(md, contains('# 测试会话'));
    expect(md, contains('**用户**'));
    expect(md, contains('你好'));
    expect(md, contains('- 附件：note.pdf'));
    expect(md, contains('**助手**'));
    expect(md, contains('你好！'));
    expect(md, isNot(contains('另一条分支')));
  });

  test('toMarkdown labels summary nodes', () {
    final session = ChatSession(
      id: 's2',
      title: '压缩会话',
      createdAt: DateTime(2024, 1, 1),
      updatedAt: DateTime(2024, 1, 1),
      activeLeafId: 'sum1',
      messages: [
        ChatMessage(
          id: 'sum1',
          role: ChatRole.assistant,
          content: '前文摘要',
          createdAt: DateTime(2024, 1, 1),
          coversMessageIds: const ['u0', 'a0'],
        ),
      ],
    );

    final md = SessionShare.toMarkdown(session);
    expect(md, contains('**摘要**'));
    expect(md, contains('前文摘要'));
  });
}
