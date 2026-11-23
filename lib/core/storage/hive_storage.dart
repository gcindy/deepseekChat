import 'package:hive_flutter/hive_flutter.dart';

/// Thin Hive bootstrap helpers used at app startup.
abstract final class HiveStorage {
  static const String sessionsBox = 'chat_sessions';
  static const String settingsBox = 'app_settings';

  static const String sessionsListKey = 'sessions';
  static const String activeSessionIdKey = 'active_session_id';
  static const String groupsListKey = 'groups';

  static Future<void> init() async {
    await Hive.initFlutter();
    await Future.wait([
      Hive.openBox(sessionsBox),
      Hive.openBox(settingsBox),
    ]);
  }

  static Box get sessions => Hive.box(sessionsBox);

  static Box get settings => Hive.box(settingsBox);
}
