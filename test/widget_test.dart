import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:deepseek_tool/app.dart';
import 'package:deepseek_tool/core/storage/hive_storage.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    Hive.init('./.dart_tool/test_hive');
    await Future.wait([
      Hive.openBox(HiveStorage.sessionsBox),
      Hive.openBox(HiveStorage.settingsBox),
    ]);
  });

  tearDownAll(() async {
    await Hive.deleteFromDisk();
  });

  testWidgets('DeepSeekChat smoke test', (tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: DeepSeekApp(),
      ),
    );

    expect(find.text('嗨！今天想聊些什么？'), findsOneWidget);
    expect(find.text('深度思考'), findsOneWidget);
    expect(find.text('智能搜索'), findsOneWidget);
  });
}
