import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../providers/balance_provider.dart';
import '../providers/settings_provider.dart';
import '../services/deepseek_api.dart';

/// App settings: API Key, current balance, and usage quota.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  late final TextEditingController _apiKeyController;
  var _obscureKey = true;
  var _savingKey = false;

  @override
  void initState() {
    super.initState();
    _apiKeyController = TextEditingController(
      text: ref.read(settingsProvider).apiKey,
    );
  }

  @override
  void dispose() {
    _apiKeyController.dispose();
    super.dispose();
  }

  Future<void> _saveApiKey() async {
    setState(() => _savingKey = true);
    try {
      await ref
          .read(settingsProvider.notifier)
          .setApiKey(_apiKeyController.text);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('API Key 已保存')),
        );
      }
    } finally {
      if (mounted) setState(() => _savingKey = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasApiKey = ref.watch(settingsProvider.select((s) => s.hasApiKey));
    final balanceAsync = ref.watch(balanceProvider);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('设置'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          const _SectionLabel('API Key'),
          const SizedBox(height: 8),
          TextField(
            controller: _apiKeyController,
            obscureText: _obscureKey,
            decoration: InputDecoration(
              hintText: 'sk-...',
              helperText: '也可通过 --dart-define=DEEPSEEK_API_KEY 注入',
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                tooltip: _obscureKey ? '显示' : '隐藏',
                onPressed: () => setState(() => _obscureKey = !_obscureKey),
                icon: Icon(
                  _obscureKey
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton(
              onPressed: _savingKey ? null : _saveApiKey,
              child: _savingKey
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('保存'),
            ),
          ),
          const SizedBox(height: 28),
          Row(
            children: [
              const Expanded(child: _SectionLabel('账户额度')),
              IconButton(
                tooltip: '刷新余额',
                onPressed: !hasApiKey
                    ? null
                    : () => ref.read(balanceProvider.notifier).refresh(),
                icon: const Icon(Icons.refresh, size: 20),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _BalanceCard(
            hasApiKey: hasApiKey,
            balanceAsync: balanceAsync,
            onRetry: () => ref.read(balanceProvider.notifier).refresh(),
          ),
        ],
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: AppColors.textSecondary,
      ),
    );
  }
}

class _BalanceCard extends StatelessWidget {
  const _BalanceCard({
    required this.hasApiKey,
    required this.balanceAsync,
    required this.onRetry,
  });

  final bool hasApiKey;
  final AsyncValue<UserBalance?> balanceAsync;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.sidebarBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: !hasApiKey
            ? const Text(
                '请先配置 API Key 后再查询余额',
                style: TextStyle(color: AppColors.textSecondary, fontSize: 14),
              )
            : balanceAsync.when(
                loading: () => const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Center(
                    child: SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                ),
                error: (error, _) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      error.toString(),
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: onRetry,
                      child: const Text('重试'),
                    ),
                  ],
                ),
                data: (balance) {
                  if (balance == null) {
                    return const Text(
                      '暂无余额数据',
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 14,
                      ),
                    );
                  }
                  final info = balance.primary;
                  if (info == null) {
                    return const Text(
                      '账户暂无额度信息',
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 14,
                      ),
                    );
                  }
                  final symbol = _currencySymbol(info.currency);
                  return Column(
                    children: [
                      _BalanceRow(
                        label: '当前余额',
                        value: '$symbol${info.totalBalance}',
                        emphasize: true,
                      ),
                      const Divider(height: 20, color: AppColors.border),
                      _BalanceRow(
                        label: '赠送额度',
                        value: '$symbol${info.grantedBalance}',
                      ),
                      const SizedBox(height: 10),
                      _BalanceRow(
                        label: '充值余额',
                        value: '$symbol${info.toppedUpBalance}',
                      ),
                      const SizedBox(height: 10),
                      _BalanceRow(
                        label: '可用状态',
                        value: balance.isAvailable ? '可用' : '余额不足',
                        valueColor: balance.isAvailable
                            ? AppColors.webSearch
                            : const Color(0xFFD14343),
                      ),
                    ],
                  );
                },
              ),
      ),
    );
  }

  static String _currencySymbol(String currency) {
    switch (currency.toUpperCase()) {
      case 'CNY':
        return '¥';
      case 'USD':
        return '\$';
      default:
        return currency.isEmpty ? '' : '$currency ';
    }
  }
}

class _BalanceRow extends StatelessWidget {
  const _BalanceRow({
    required this.label,
    required this.value,
    this.emphasize = false,
    this.valueColor,
  });

  final String label;
  final String value;
  final bool emphasize;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontSize: emphasize ? 15 : 14,
              fontWeight: emphasize ? FontWeight.w600 : FontWeight.w400,
              color: AppColors.textPrimary,
            ),
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: emphasize ? 18 : 14,
            fontWeight: emphasize ? FontWeight.w700 : FontWeight.w500,
            color: valueColor ?? AppColors.textPrimary,
          ),
        ),
      ],
    );
  }
}
