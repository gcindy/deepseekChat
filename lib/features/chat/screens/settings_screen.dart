import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../providers/balance_provider.dart';
import '../providers/settings_provider.dart';
import '../services/deepseek_api.dart';
import 'cost_dashboard_screen.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  late final TextEditingController _apiKeyController;
  late final TextEditingController _locationController;
  var _obscureKey = true;
  var _savingKey = false;

  @override
  void initState() {
    super.initState();
    final settings = ref.read(settingsProvider);
    _apiKeyController = TextEditingController(text: settings.apiKey);
    _locationController = TextEditingController(text: settings.userLocation);
  }

  @override
  void dispose() {
    _apiKeyController.dispose();
    _locationController.dispose();
    super.dispose();
  }

  Future<void> _saveApiKey() async {
    setState(() => _savingKey = true);
    try {
      await ref.read(settingsProvider.notifier).setApiKey(_apiKeyController.text);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('API Key 已保存')),
        );
      }
    } finally {
      if (mounted) setState(() => _savingKey = false);
    }
  }

  Future<void> _saveLocation() async {
    await ref.read(settingsProvider.notifier).setUserLocation(_locationController.text);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('地区已保存'), duration: Duration(seconds: 1)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final hasApiKey = settings.hasApiKey;
    final balanceAsync = ref.watch(balanceProvider);

    return Scaffold(
      backgroundColor: AppColors.of(context).background,
      appBar: AppBar(title: const Text('API 设置')),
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
                icon: Icon(_obscureKey ? Icons.visibility_outlined : Icons.visibility_off_outlined),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton(
              onPressed: _savingKey ? null : _saveApiKey,
              child: _savingKey
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('保存'),
            ),
          ),
          const SizedBox(height: 28),
          const _SectionLabel('安全与上下文'),
          const SizedBox(height: 8),
          _SettingsCard(
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('内容安全校验'),
                subtitle: const Text('开启 safety_check（high），公开使用建议保持开启'),
                value: settings.safetyCheckEnabled,
                onChanged: (v) => ref.read(settingsProvider.notifier).setSafetyCheckEnabled(v),
              ),
              Divider(height: 1, color: AppColors.of(context).border),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('用户元数据'),
                subtitle: const Text('自动注入日期 / 地区 / 语言（latest_reminder）'),
                value: settings.userMetadataEnabled,
                onChanged: (v) => ref.read(settingsProvider.notifier).setUserMetadataEnabled(v),
              ),
              if (settings.userMetadataEnabled) ...[
                const SizedBox(height: 8),
                TextField(
                  controller: _locationController,
                  decoration: const InputDecoration(
                    labelText: '地区（可选）',
                    hintText: '例如：上海',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  onSubmitted: (_) => _saveLocation(),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(onPressed: _saveLocation, child: const Text('保存地区')),
                ),
              ],
              Divider(height: 1, color: AppColors.of(context).border),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('消耗预估'),
                subtitle: const Text('输入栏显示预估，回答后显示本次 tokens / 费用'),
                value: settings.showCostEstimate,
                onChanged: (v) => ref.read(settingsProvider.notifier).setShowCostEstimate(v),
              ),
              Divider(height: 1, color: AppColors.of(context).border),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('成本明细看板'),
                subtitle: const Text('按会话 / 日期汇总本地调用费用'),
                trailing: Icon(
                  Icons.chevron_right,
                  color: AppColors.of(context).textSecondary,
                ),
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const CostDashboardScreen(),
                    ),
                  );
                },
              ),
            ],
          ),
          const SizedBox(height: 28),
          Row(
            children: [
              const Expanded(child: _SectionLabel('账户额度')),
              IconButton(
                tooltip: '刷新余额',
                onPressed: !hasApiKey ? null : () => ref.read(balanceProvider.notifier).refresh(),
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
          const SizedBox(height: 12),
          Text(
            '费用按官方 Flash 价表估算（含峰时 / 缓存命中差异）。服务端联网搜索不再按次计费，主要成本来自上下文 token。',
            style: TextStyle(fontSize: 12, height: 1.45, color: AppColors.of(context).textSecondary),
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
      style: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: AppColors.of(context).textSecondary,
      ),
    );
  }
}

class _SettingsCard extends StatelessWidget {
  const _SettingsCard({required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.of(context).sidebarBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.of(context).border),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: Column(children: children),
      ),
    );
  }
}

class _BalanceCard extends StatelessWidget {
  const _BalanceCard({required this.hasApiKey, required this.balanceAsync, required this.onRetry});
  final bool hasApiKey;
  final AsyncValue<UserBalance?> balanceAsync;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.of(context).sidebarBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.of(context).border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: !hasApiKey
            ? Text(
                '请先配置 API Key 后再查询余额',
                style: TextStyle(color: AppColors.of(context).textSecondary, fontSize: 14),
              )
            : balanceAsync.when(
                loading: () => const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))),
                ),
                error: (error, _) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      error.toString(),
                      style: TextStyle(color: AppColors.of(context).textSecondary, fontSize: 14),
                    ),
                    const SizedBox(height: 8),
                    TextButton(onPressed: onRetry, child: const Text('重试')),
                  ],
                ),
                data: (balance) {
                  if (balance == null) {
                    return Text(
                      '暂无余额数据',
                      style: TextStyle(color: AppColors.of(context).textSecondary, fontSize: 14),
                    );
                  }
                  final info = balance.primary;
                  if (info == null) {
                    return Text(
                      '账户暂无额度信息',
                      style: TextStyle(color: AppColors.of(context).textSecondary, fontSize: 14),
                    );
                  }
                  final symbol = info.currency.toUpperCase() == 'CNY' ? '¥' : (info.currency.toUpperCase() == 'USD' ? '\$' : '${info.currency} ');
                  return Column(
                    children: [
                      _BalanceRow(label: '当前余额', value: '$symbol${info.totalBalance}', emphasize: true),
                      Divider(height: 20, color: AppColors.of(context).border),
                      _BalanceRow(label: '赠送额度', value: '$symbol${info.grantedBalance}'),
                      const SizedBox(height: 10),
                      _BalanceRow(label: '充值余额', value: '$symbol${info.toppedUpBalance}'),
                      const SizedBox(height: 10),
                      _BalanceRow(
                        label: '可用状态',
                        value: balance.isAvailable ? '可用' : '余额不足',
                        valueColor: balance.isAvailable ? AppColors.webSearch : const Color(0xFFD14343),
                      ),
                    ],
                  );
                },
              ),
      ),
    );
  }
}

class _BalanceRow extends StatelessWidget {
  const _BalanceRow({required this.label, required this.value, this.emphasize = false, this.valueColor});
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
              color: AppColors.of(context).textPrimary,
            ),
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: emphasize ? 18 : 14,
            fontWeight: emphasize ? FontWeight.w700 : FontWeight.w500,
            color: valueColor ?? AppColors.of(context).textPrimary,
          ),
        ),
      ],
    );
  }
}
