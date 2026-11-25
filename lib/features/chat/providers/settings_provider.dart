import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/api_constants.dart';
import '../../../core/storage/hive_storage.dart';
import '../models/session_sort_mode.dart';

export '../models/session_sort_mode.dart';

/// Persisted appearance preference (maps to Flutter [ThemeMode]).
enum AppThemePreference {
  system,
  light,
  dark;

  static AppThemePreference fromStorage(String? raw) {
    return switch (raw) {
      'light' => AppThemePreference.light,
      'dark' => AppThemePreference.dark,
      _ => AppThemePreference.system,
    };
  }

  String get storageValue => name;

  ThemeMode get themeMode => switch (this) {
        AppThemePreference.light => ThemeMode.light,
        AppThemePreference.dark => ThemeMode.dark,
        AppThemePreference.system => ThemeMode.system,
      };

  String get label => switch (this) {
        AppThemePreference.system => '跟随系统',
        AppThemePreference.light => '浅色',
        AppThemePreference.dark => '深色',
      };
}

class AppSettings {
  const AppSettings({
    this.apiKey = '',
    this.safetyCheckEnabled = true,
    this.userMetadataEnabled = true,
    this.userLocation = '',
    this.showCostEstimate = true,
    this.themePreference = AppThemePreference.system,
    this.sessionSortMode = SessionSortMode.time,
  });

  final String apiKey;
  final bool safetyCheckEnabled;
  final bool userMetadataEnabled;
  final String userLocation;
  final bool showCostEstimate;
  final AppThemePreference themePreference;
  final SessionSortMode sessionSortMode;

  String get resolvedApiKey {
    final stored = apiKey.trim();
    if (stored.isNotEmpty) return stored;
    return ApiConstants.apiKeyFromEnv.trim();
  }

  bool get hasApiKey => resolvedApiKey.isNotEmpty;

  AppSettings copyWith({
    String? apiKey,
    bool? safetyCheckEnabled,
    bool? userMetadataEnabled,
    String? userLocation,
    bool? showCostEstimate,
    AppThemePreference? themePreference,
    SessionSortMode? sessionSortMode,
  }) {
    return AppSettings(
      apiKey: apiKey ?? this.apiKey,
      safetyCheckEnabled: safetyCheckEnabled ?? this.safetyCheckEnabled,
      userMetadataEnabled: userMetadataEnabled ?? this.userMetadataEnabled,
      userLocation: userLocation ?? this.userLocation,
      showCostEstimate: showCostEstimate ?? this.showCostEstimate,
      themePreference: themePreference ?? this.themePreference,
      sessionSortMode: sessionSortMode ?? this.sessionSortMode,
    );
  }
}

class SettingsNotifier extends Notifier<AppSettings> {
  @override
  AppSettings build() {
    final stored =
        HiveStorage.settings.get(ApiConstants.hiveApiKey, defaultValue: '')
            as String;
    final themeRaw =
        HiveStorage.settings.get(ApiConstants.hiveThemeMode) as String?;
    final sortRaw =
        HiveStorage.settings.get(ApiConstants.hiveSessionSortMode) as String?;
    return AppSettings(
      apiKey: stored,
      safetyCheckEnabled: _bool(ApiConstants.hiveSafetyCheck, true),
      userMetadataEnabled: _bool(ApiConstants.hiveUserMetadata, true),
      userLocation:
          HiveStorage.settings.get(ApiConstants.hiveUserLocation, defaultValue: '')
              as String? ??
          '',
      showCostEstimate: _bool(ApiConstants.hiveShowCostEstimate, true),
      themePreference: AppThemePreference.fromStorage(themeRaw),
      sessionSortMode: SessionSortMode.fromStorage(sortRaw),
    );
  }

  bool _bool(String key, bool fallback) {
    final raw = HiveStorage.settings.get(key);
    if (raw is bool) return raw;
    return fallback;
  }

  Future<void> setApiKey(String value) async {
    await HiveStorage.settings.put(ApiConstants.hiveApiKey, value.trim());
    state = state.copyWith(apiKey: value.trim());
  }

  Future<void> setSafetyCheckEnabled(bool value) async {
    await HiveStorage.settings.put(ApiConstants.hiveSafetyCheck, value);
    state = state.copyWith(safetyCheckEnabled: value);
  }

  Future<void> setUserMetadataEnabled(bool value) async {
    await HiveStorage.settings.put(ApiConstants.hiveUserMetadata, value);
    state = state.copyWith(userMetadataEnabled: value);
  }

  Future<void> setUserLocation(String value) async {
    final trimmed = value.trim();
    await HiveStorage.settings.put(ApiConstants.hiveUserLocation, trimmed);
    state = state.copyWith(userLocation: trimmed);
  }

  Future<void> setShowCostEstimate(bool value) async {
    await HiveStorage.settings.put(ApiConstants.hiveShowCostEstimate, value);
    state = state.copyWith(showCostEstimate: value);
  }

  Future<void> setThemePreference(AppThemePreference value) async {
    await HiveStorage.settings.put(
      ApiConstants.hiveThemeMode,
      value.storageValue,
    );
    state = state.copyWith(themePreference: value);
  }

  Future<void> setSessionSortMode(SessionSortMode value) async {
    await HiveStorage.settings.put(
      ApiConstants.hiveSessionSortMode,
      value.storageValue,
    );
    state = state.copyWith(sessionSortMode: value);
  }
}

final settingsProvider = NotifierProvider<SettingsNotifier, AppSettings>(
  SettingsNotifier.new,
);
