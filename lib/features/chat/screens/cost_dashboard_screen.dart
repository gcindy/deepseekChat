import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../providers/chat_provider.dart';
import '../providers/cost_ledger_provider.dart';
import '../services/cost_ledger.dart';
import '../services/pricing.dart';

/// Personal cost breakdown board aggregated from local chat history.
class CostDashboardScreen extends ConsumerWidget {
  const CostDashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ledger = ref.watch(costLedgerProvider);
    final period = ref.watch(costPeriodProvider);
    final colors = AppColors.of(context);

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(title: const Text('成本明细')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          _PeriodSelector(
            value: period,
            onChanged: (v) => ref.read(costPeriodProvider.notifier).setPeriod(v),
          ),
          const SizedBox(height: 16),
          _SummaryCard(ledger: ledger),
          const SizedBox(height: 20),
          const _SectionLabel('用量拆分'),
          const SizedBox(height: 8),
          _TokenBreakdownCard(ledger: ledger),
          const SizedBox(height: 20),
          const _SectionLabel('每日趋势'),
          const SizedBox(height: 8),
          _DailyTrendCard(days: ledger.days),
          const SizedBox(height: 20),
          const _SectionLabel('会话排行'),
          const SizedBox(height: 8),
          _SessionRankCard(
            sessions: ledger.sessions,
            onOpen: (sessionId) {
              ref.read(chatProvider.notifier).selectSession(sessionId);
              Navigator.of(context).popUntil((route) => route.isFirst);
            },
          ),
          const SizedBox(height: 20),
          const _SectionLabel('调用明细'),
          const SizedBox(height: 8),
          _TurnListCard(turns: ledger.turns),
          const SizedBox(height: 16),
          Text(
            '费用按本地记录的 tokens 与官方 Flash 价表估算（含峰时 / 缓存命中）。'
            '含分支重试等实际请求，可能高于当前可见对话。',
            style: TextStyle(
              fontSize: 12,
              height: 1.45,
              color: colors.textSecondary,
            ),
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

class _CardShell extends StatelessWidget {
  const _CardShell({required this.child, this.padding});
  final Widget child;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.of(context).sidebarBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.of(context).border),
      ),
      child: Padding(
        padding: padding ?? const EdgeInsets.all(16),
        child: child,
      ),
    );
  }
}

class _PeriodSelector extends StatelessWidget {
  const _PeriodSelector({required this.value, required this.onChanged});
  final CostPeriod value;
  final ValueChanged<CostPeriod> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final period in CostPeriod.values)
          ChoiceChip(
            label: Text(period.label),
            selected: value == period,
            onSelected: (_) => onChanged(period),
            selectedColor: AppColors.primary.withValues(
              alpha: colors.isDark ? 0.28 : 0.14,
            ),
            labelStyle: TextStyle(
              fontSize: 13,
              fontWeight: value == period ? FontWeight.w600 : FontWeight.w500,
              color: value == period ? AppColors.primary : colors.textPrimary,
            ),
            side: BorderSide(
              color: value == period ? AppColors.primary : colors.border,
            ),
            backgroundColor: colors.surface,
            showCheckmark: false,
            visualDensity: VisualDensity.compact,
          ),
      ],
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.ledger});
  final CostLedgerSummary ledger;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    if (ledger.isEmpty) {
      return _CardShell(
        child: Text(
          '所选时间范围内暂无计费记录。完成对话并产生用量后会显示在这里。',
          style: TextStyle(fontSize: 14, height: 1.45, color: colors.textSecondary),
        ),
      );
    }

    return _CardShell(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '估算费用',
            style: TextStyle(fontSize: 13, color: colors.textSecondary),
          ),
          const SizedBox(height: 6),
          Text(
            DeepSeekPricing.formatCny(ledger.totalCostUsd),
            style: TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.w700,
              color: colors.textPrimary,
              height: 1.1,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            DeepSeekPricing.formatUsd(ledger.totalCostUsd),
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: colors.textSecondary,
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _MetricTile(
                  label: '调用次数',
                  value: '${ledger.turnCount}',
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _MetricTile(
                  label: '总 Tokens',
                  value: _formatCount(ledger.totalTokens),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _MetricTile(
                  label: '涉及会话',
                  value: '${ledger.sessions.length}',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: colors.border),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              label,
              style: TextStyle(fontSize: 12, color: colors.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

class _TokenBreakdownCard extends StatelessWidget {
  const _TokenBreakdownCard({required this.ledger});
  final CostLedgerSummary ledger;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    if (ledger.isEmpty) {
      return _CardShell(
        child: Text(
          '暂无用量拆分',
          style: TextStyle(color: colors.textSecondary, fontSize: 14),
        ),
      );
    }

    return _CardShell(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(
        children: [
          _BreakdownRow(label: '输入 Tokens', value: _formatCount(ledger.promptTokens)),
          Divider(height: 1, color: colors.border),
          _BreakdownRow(
            label: '输出 Tokens',
            value: _formatCount(ledger.completionTokens),
          ),
          Divider(height: 1, color: colors.border),
          _BreakdownRow(
            label: '缓存命中',
            value: _formatCount(ledger.cacheHitTokens),
          ),
          Divider(height: 1, color: colors.border),
          _BreakdownRow(
            label: '缓存未命中',
            value: _formatCount(ledger.cacheMissTokens),
          ),
          if (ledger.reasoningTokens > 0) ...[
            Divider(height: 1, color: colors.border),
            _BreakdownRow(
              label: '推理 Tokens',
              value: _formatCount(ledger.reasoningTokens),
            ),
          ],
        ],
      ),
    );
  }
}

class _BreakdownRow extends StatelessWidget {
  const _BreakdownRow({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(fontSize: 14, color: colors.textPrimary),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: colors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

class _DailyTrendCard extends StatelessWidget {
  const _DailyTrendCard({required this.days});
  final List<CostDayBucket> days;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    if (days.isEmpty) {
      return _CardShell(
        child: Text(
          '暂无每日数据',
          style: TextStyle(color: colors.textSecondary, fontSize: 14),
        ),
      );
    }

    final maxCost = days
        .map((d) => d.costUsd)
        .fold<double>(0, (a, b) => a > b ? a : b);
    final recent = days.length > 14 ? days.sublist(days.length - 14) : days;

    return _CardShell(
      child: Column(
        children: [
          for (var i = 0; i < recent.length; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            _DayBar(day: recent[i], maxCost: maxCost <= 0 ? 1 : maxCost),
          ],
        ],
      ),
    );
  }
}

class _DayBar extends StatelessWidget {
  const _DayBar({required this.day, required this.maxCost});
  final CostDayBucket day;
  final double maxCost;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final ratio = (day.costUsd / maxCost).clamp(0.0, 1.0);
    final label =
        '${day.day.month.toString().padLeft(2, '0')}-${day.day.day.toString().padLeft(2, '0')}';

    return Row(
      children: [
        SizedBox(
          width: 44,
          child: Text(
            label,
            style: TextStyle(fontSize: 12, color: colors.textSecondary),
          ),
        ),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: SizedBox(
              height: 10,
              child: Stack(
                children: [
                  ColoredBox(color: colors.border.withValues(alpha: 0.45)),
                  FractionallySizedBox(
                    widthFactor: ratio == 0 ? 0.02 : ratio,
                    child: const ColoredBox(color: AppColors.primary),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        SizedBox(
          width: 72,
          child: Text(
            DeepSeekPricing.formatCny(day.costUsd),
            textAlign: TextAlign.right,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: colors.textPrimary,
            ),
          ),
        ),
      ],
    );
  }
}

class _SessionRankCard extends StatelessWidget {
  const _SessionRankCard({required this.sessions, required this.onOpen});
  final List<CostSessionBucket> sessions;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    if (sessions.isEmpty) {
      return _CardShell(
        child: Text(
          '暂无会话费用',
          style: TextStyle(color: colors.textSecondary, fontSize: 14),
        ),
      );
    }

    final top = sessions.take(8).toList();
    return _CardShell(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          for (var i = 0; i < top.length; i++) ...[
            if (i > 0) Divider(height: 1, color: colors.border),
            InkWell(
              onTap: () => onOpen(top[i].sessionId),
              borderRadius: BorderRadius.vertical(
                top: i == 0 ? const Radius.circular(12) : Radius.zero,
                bottom: i == top.length - 1
                    ? const Radius.circular(12)
                    : Radius.zero,
              ),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Row(
                  children: [
                    SizedBox(
                      width: 22,
                      child: Text(
                        '${i + 1}',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: i < 3
                              ? AppColors.primary
                              : colors.textSecondary,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            top[i].title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                              color: colors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${top[i].turns} 次 · ${_formatCount(top[i].totalTokens)} tokens',
                            style: TextStyle(
                              fontSize: 12,
                              color: colors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      DeepSeekPricing.formatCny(top[i].costUsd),
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _TurnListCard extends StatelessWidget {
  const _TurnListCard({required this.turns});
  final List<CostTurnRecord> turns;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    if (turns.isEmpty) {
      return _CardShell(
        child: Text(
          '暂无调用明细',
          style: TextStyle(color: colors.textSecondary, fontSize: 14),
        ),
      );
    }

    final recent = turns.take(40).toList();
    return _CardShell(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          for (var i = 0; i < recent.length; i++) ...[
            if (i > 0) Divider(height: 1, color: colors.border),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: _TurnRow(turn: recent[i]),
            ),
          ],
          if (turns.length > recent.length)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
              child: Text(
                '仅展示最近 ${recent.length} 条，共 ${turns.length} 次调用',
                style: TextStyle(fontSize: 12, color: colors.textSecondary),
              ),
            ),
        ],
      ),
    );
  }
}

class _TurnRow extends StatelessWidget {
  const _TurnRow({required this.turn});
  final CostTurnRecord turn;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final time =
        '${turn.createdAt.month.toString().padLeft(2, '0')}-'
        '${turn.createdAt.day.toString().padLeft(2, '0')} '
        '${turn.createdAt.hour.toString().padLeft(2, '0')}:'
        '${turn.createdAt.minute.toString().padLeft(2, '0')}';
    final flags = <String>[
      if (turn.deepThink) '深度思考',
      if (turn.webSearch) '联网',
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                turn.sessionTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: colors.textPrimary,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              DeepSeekPricing.formatCny(turn.costUsd),
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: colors.textPrimary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          [
            time,
            '${turn.usage.promptTokens}+${turn.usage.completionTokens} tokens',
            DeepSeekPricing.formatUsd(turn.costUsd),
            ...flags,
          ].join(' · '),
          style: TextStyle(fontSize: 12, height: 1.35, color: colors.textSecondary),
        ),
      ],
    );
  }
}

String _formatCount(int value) {
  if (value >= 1000000) {
    return '${(value / 1000000).toStringAsFixed(value % 1000000 == 0 ? 0 : 1)}M';
  }
  if (value >= 1000) {
    return '${(value / 1000).toStringAsFixed(value % 1000 == 0 ? 0 : 1)}K';
  }
  return '$value';
}
