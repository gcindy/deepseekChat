import 'package:deepseek_tool/features/chat/models/chat_message.dart';
import 'package:deepseek_tool/features/chat/services/stream_resume.dart';
import 'package:flutter_test/flutter_test.dart';

ChatMessage _assistant({
  String content = '',
  String? reasoning,
  MessageStatus status = MessageStatus.streaming,
  bool webSearch = false,
  bool readUrl = false,
  List<Map<String, dynamic>>? serverToolCalls,
}) {
  return ChatMessage(
    id: 'a1',
    parentId: 'u1',
    role: ChatRole.assistant,
    content: content,
    createdAt: DateTime(2024, 1, 1),
    status: status,
    reasoningContent: reasoning,
    webSearch: webSearch,
    readUrl: readUrl,
    serverToolCalls: serverToolCalls,
  );
}

void main() {
  test('empty checkpoint → fresh', () {
    expect(StreamResume.modeFor(_assistant()), StreamResumeMode.fresh);
  });

  test('partial text without web tools → prefixContinue', () {
    expect(
      StreamResume.modeFor(_assistant(content: 'Hello')),
      StreamResumeMode.prefixContinue,
    );
    expect(
      StreamResume.modeFor(_assistant(reasoning: 'thinking…')),
      StreamResumeMode.prefixContinue,
    );
  });

  test('web search / read-url / tool calls → restartSameTurn', () {
    expect(
      StreamResume.modeFor(_assistant(content: 'Hi', webSearch: true)),
      StreamResumeMode.restartSameTurn,
    );
    expect(
      StreamResume.modeFor(_assistant(content: 'Hi', readUrl: true)),
      StreamResumeMode.restartSameTurn,
    );
    expect(
      StreamResume.modeFor(
        _assistant(
          content: 'Hi',
          serverToolCalls: [
            {'index': 0},
          ],
        ),
      ),
      StreamResumeMode.restartSameTurn,
    );
  });

  test('findResumableAssistant picks trailing streaming assistant', () {
    final path = [
      ChatMessage(
        id: 'u1',
        role: ChatRole.user,
        content: 'q',
        createdAt: DateTime(2024, 1, 1),
      ),
      _assistant(content: 'partial'),
    ];
    expect(StreamResume.findResumableAssistant(path)?.id, 'a1');
    expect(
      StreamResume.findResumableAssistant([
        path.first,
        _assistant(content: 'done', status: MessageStatus.completed),
      ]),
      isNull,
    );
  });
}
