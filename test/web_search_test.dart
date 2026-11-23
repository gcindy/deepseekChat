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

    test('formats read_link started with url', () {
      final label = activityLabelFromToolEvent({
        'type': 'call_started',
        'call': {
          'action': {
            'type': 'read_link',
            'url': 'https://example.com/post',
          },
        },
      });
      expect(label, '正在阅读：https://example.com/post');
    });

    test('formats read_link completed', () {
      final label = activityLabelFromToolEvent({
        'type': 'call_completed',
        'call': {
          'action': {
            'type': 'read_link',
            'url': 'https://example.com/post',
          },
        },
      });
      expect(label, '链接阅读完成');
    });
  });

  group('sourcesFromServerToolCalls read_link', () {
    test('collects page from deepseek_read_url call', () {
      final sources = sourcesFromServerToolCalls([
        {
          'index': 0,
          'calls': [
            {
              'id': 'srvtoolu_rl_00',
              'type': 'deepseek_read_url',
              'kind': 'read_link',
              'action': {
                'type': 'read_link',
                'url': 'https://example.com/post',
              },
              'status': 'completed',
              'page': {
                'url': 'https://example.com/post',
                'title': 'Example Post',
                'published_at': '2026-01-02',
              },
              'signature': 'encrypted-page',
            },
          ],
        },
      ]);

      expect(sources, hasLength(1));
      expect(sources.first.url, 'https://example.com/post');
      expect(sources.first.title, 'Example Post');
    });
  });

  group('ChatMessage.toApiJson read_url', () {
    test('echoes read_link server_tool_calls with signature', () {
      final message = ChatMessage(
        id: 'a1',
        role: ChatRole.assistant,
        content: '这是摘要',
        createdAt: DateTime(2026, 1, 1),
        serverToolCalls: [
          {
            'index': 0,
            'calls': [
              {
                'index': 0,
                'id': 'srvtoolu_rl_00',
                'type': 'deepseek_read_url',
                'kind': 'read_link',
                'action': {
                  'type': 'read_link',
                  'url': 'https://example.com',
                },
                'status': 'completed',
                'page': {
                  'url': 'https://example.com',
                  'title': 'Example Domain',
                  'published_at': null,
                },
                'signature': 'tQU8k+8Ko7MY5XDAvJd0...',
              },
            ],
          },
        ],
      );

      final json = message.toApiJson();
      expect(json['role'], 'assistant');
      expect(json['server_tool_calls'], isA<List>());
      final step = (json['server_tool_calls'] as List).first as Map;
      final call = (step['calls'] as List).first as Map;
      expect(call['type'], 'deepseek_read_url');
      expect(call['signature'], 'tQU8k+8Ko7MY5XDAvJd0...');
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
