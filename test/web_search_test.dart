import 'package:deepseek_tool/features/chat/models/chat_message.dart';
import 'package:deepseek_tool/features/chat/models/web_search.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('activityLabelFromToolEvent', () {
    test('formats search started with queries', () {
      final label = activityLabelFromToolEvent({
        'type': 'call_started',
        'call': {
          'action': {
            'type': 'search',
            'queries': ['冰岛人口', 'Iceland population'],
          },
        },
      });
      expect(label, '正在搜索：冰岛人口、Iceland population');
    });

    test('formats open_page completed', () {
      final label = activityLabelFromToolEvent({
        'type': 'call_completed',
        'call': {
          'action': {'type': 'open_page', 'url': 'https://example.com'},
        },
      });
      expect(label, '已打开网页');
    });
  });

  group('sourcesFromServerToolCalls', () {
    test('dedupes sources across steps', () {
      final sources = sourcesFromServerToolCalls([
        {
          'index': 0,
          'calls': [
            {
              'sources': [
                {
                  'url': 'https://a.example/1',
                  'title': 'A',
                  'site_name': 'A Site',
                },
                {
                  'url': 'https://b.example/2',
                  'title': 'B',
                },
              ],
            },
          ],
        },
        {
          'index': 1,
          'calls': [
            {
              'sources': [
                {'url': 'https://a.example/1', 'title': 'A again'},
              ],
              'page': {
                'url': 'https://c.example/3',
                'title': 'C',
              },
            },
          ],
        },
      ]);

      expect(sources.map((s) => s.url).toList(), [
        'https://a.example/1',
        'https://b.example/2',
        'https://c.example/3',
      ]);
    });
  });

  group('ChatMessage.toApiJson', () {
    test('echoes server_tool_calls on assistant', () {
      final message = ChatMessage(
        id: 'a1',
        role: ChatRole.assistant,
        content: '回答',
        createdAt: DateTime(2026, 1, 1),
        reasoningContent: '思考',
        serverToolCalls: [
          {
            'index': 0,
            'calls': [
              {
                'id': 'srvtoolu_s_00',
                'type': 'deepseek_web_search',
                'kind': 'search',
              },
            ],
          },
        ],
      );

      final json = message.toApiJson();
      expect(json['role'], 'assistant');
      expect(json['content'], '回答');
      expect(json['reasoning_content'], '思考');
      expect(json['server_tool_calls'], isA<List>());
      expect((json['server_tool_calls'] as List).length, 1);
    });
  });
}
