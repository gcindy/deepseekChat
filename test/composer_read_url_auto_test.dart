import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:deepseek_tool/features/chat/providers/composer_provider.dart';

void main() {
  late ProviderContainer container;

  setUp(() {
    container = ProviderContainer();
    addTearDown(container.dispose);
  });

  test('auto-enables readUrl when text gains an http(s) URL', () {
    container
        .read(composerProvider.notifier)
        .setText('帮我看看 https://example.com/a');
    expect(container.read(composerProvider).readUrlEnabled, isTrue);
  });

  test('auto-disables readUrl when URL is removed', () {
    final notifier = container.read(composerProvider.notifier);
    notifier.setText('https://example.com');
    expect(container.read(composerProvider).readUrlEnabled, isTrue);
    notifier.setText('没有链接了');
    expect(container.read(composerProvider).readUrlEnabled, isFalse);
  });

  test('manual off while URL present is respected until URL is removed', () {
    final notifier = container.read(composerProvider.notifier);
    notifier.setText('https://example.com');
    expect(container.read(composerProvider).readUrlEnabled, isTrue);

    notifier.toggleReadUrl();
    expect(container.read(composerProvider).readUrlEnabled, isFalse);

    notifier.setText('继续 https://example.com/b');
    expect(container.read(composerProvider).readUrlEnabled, isFalse);

    notifier.setText('清掉链接');
    expect(container.read(composerProvider).readUrlEnabled, isFalse);

    notifier.setText('再贴 https://example.com/c');
    expect(container.read(composerProvider).readUrlEnabled, isTrue);
  });

  test('clear unlocks auto mode without clearing the toggle sticky state', () {
    final notifier = container.read(composerProvider.notifier);
    notifier.setText('https://example.com');
    expect(container.read(composerProvider).readUrlEnabled, isTrue);
    notifier.clear();
    expect(container.read(composerProvider).text, isEmpty);
    expect(container.read(composerProvider).readUrlEnabled, isTrue);

    notifier.setText('下一句没有链接');
    expect(container.read(composerProvider).readUrlEnabled, isFalse);
  });

  test('manual on without URL stays on while typing', () {
    final notifier = container.read(composerProvider.notifier);
    notifier.toggleReadUrl();
    expect(container.read(composerProvider).readUrlEnabled, isTrue);
    notifier.setText('没有链接，但想开着');
    expect(container.read(composerProvider).readUrlEnabled, isTrue);
  });
}
