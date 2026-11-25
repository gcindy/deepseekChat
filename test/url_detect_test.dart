import 'package:flutter_test/flutter_test.dart';

import 'package:deepseek_tool/features/chat/services/url_detect.dart';

void main() {
  group('textContainsHttpUrl', () {
    test('detects https and http links', () {
      expect(
        textContainsHttpUrl('看看 https://example.com/path?x=1'),
        isTrue,
      );
      expect(textContainsHttpUrl('http://example.com'), isTrue);
    });

    test('ignores bare domains and plain text', () {
      expect(textContainsHttpUrl('example.com 怎么样'), isFalse);
      expect(textContainsHttpUrl('请总结这段对话'), isFalse);
      expect(textContainsHttpUrl(''), isFalse);
    });

    test('detects link among other text', () {
      expect(
        textContainsHttpUrl('帮我读一下这个\nHTTPS://DeepSeek.com/a\n谢谢'),
        isTrue,
      );
    });
  });
}
