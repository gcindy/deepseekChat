import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/api_constants.dart';
import '../../../core/storage/hive_storage.dart';

class AppSettings {
  const AppSettings({this.apiKey = ''});

  final String apiKey;

  /// Effective key: Hive override, then `--dart-define=DEEPSEEK_API_KEY`.
  String get resolvedApiKey {
    final stored = apiKey.trim();
    if (stored.isNotEmpty) return stored;
    return ApiConstants.apiKeyFromEnv.trim();
  }

  bool get hasApiKey => resolvedApiKey.isNotEmpty;

  AppSettings copyWith({String? apiKey}) {
    return AppSettings(apiKey: apiKey ?? this.apiKey);
  }
}

class SettingsNotifier extends Notifier<AppSettings> {
  @override
  AppSettings build() {
    final stored =
        HiveStorage.settings.get(ApiConstants.hiveApiKey, defaultValue: '')
            as String;
    return AppSettings(apiKey: stored);
  }

  Future<void> setApiKey(String value) async {
    await HiveStorage.settings.put(ApiConstants.hiveApiKey, value.trim());
    state = state.copyWith(apiKey: value.trim());
  }
}

final settingsProvider = NotifierProvider<SettingsNotifier, AppSettings>(
  SettingsNotifier.new,
);
