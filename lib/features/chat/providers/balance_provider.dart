import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/dio_client.dart';
import '../services/deepseek_api.dart';
import 'settings_provider.dart';

/// Fetches DeepSeek account balance when an API key is available.
class BalanceNotifier extends AsyncNotifier<UserBalance?> {
  @override
  Future<UserBalance?> build() async {
    final apiKey = ref.watch(
      settingsProvider.select((s) => s.resolvedApiKey),
    );
    if (apiKey.isEmpty) return null;
    return ref.read(deepSeekApiProvider).getUserBalance(apiKey: apiKey);
  }

  Future<void> refresh() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      final apiKey = ref.read(settingsProvider).resolvedApiKey;
      if (apiKey.isEmpty) return null;
      return ref.read(deepSeekApiProvider).getUserBalance(apiKey: apiKey);
    });
  }
}

final balanceProvider =
    AsyncNotifierProvider<BalanceNotifier, UserBalance?>(BalanceNotifier.new);
