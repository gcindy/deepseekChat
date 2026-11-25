import '../models/chat_message.dart';
import '../models/chat_session.dart';
import '../models/token_usage.dart';
import 'pricing.dart';

/// Time window for the local cost dashboard.
enum CostPeriod {
  today,
  days7,
  days30,
  all,
}

extension CostPeriodX on CostPeriod {
  String get label => switch (this) {
        CostPeriod.today => '今天',
        CostPeriod.days7 => '近 7 天',
        CostPeriod.days30 => '近 30 天',
        CostPeriod.all => '全部',
      };

  DateTime? startOf(DateTime now) {
    final local = now.toLocal();
    return switch (this) {
      CostPeriod.today => DateTime(local.year, local.month, local.day),
      CostPeriod.days7 => DateTime(local.year, local.month, local.day)
          .subtract(const Duration(days: 6)),
      CostPeriod.days30 => DateTime(local.year, local.month, local.day)
          .subtract(const Duration(days: 29)),
      CostPeriod.all => null,
    };
  }
}

/// One billed assistant turn persisted in chat history.
class CostTurnRecord {
  const CostTurnRecord({
    required this.sessionId,
    required this.sessionTitle,
    required this.messageId,
    required this.createdAt,
    required this.usage,
    required this.costUsd,
    required this.deepThink,
    required this.webSearch,
  });

  final String sessionId;
  final String sessionTitle;
  final String messageId;
  final DateTime createdAt;
  final TokenUsage usage;
  final double costUsd;
  final bool deepThink;
  final bool webSearch;

  int get totalTokens => usage.totalTokens > 0
      ? usage.totalTokens
      : usage.promptTokens + usage.completionTokens;
}

class CostDayBucket {
  const CostDayBucket({
    required this.day,
    required this.costUsd,
    required this.promptTokens,
    required this.completionTokens,
    required this.turns,
  });

  final DateTime day;
  final double costUsd;
  final int promptTokens;
  final int completionTokens;
  final int turns;

  int get totalTokens => promptTokens + completionTokens;
}

class CostSessionBucket {
  const CostSessionBucket({
    required this.sessionId,
    required this.title,
    required this.costUsd,
    required this.promptTokens,
    required this.completionTokens,
    required this.turns,
    required this.lastAt,
  });

  final String sessionId;
  final String title;
  final double costUsd;
  final int promptTokens;
  final int completionTokens;
  final int turns;
  final DateTime lastAt;

  int get totalTokens => promptTokens + completionTokens;
}

class CostLedgerSummary {
  const CostLedgerSummary({
    required this.period,
    required this.turns,
    required this.days,
    required this.sessions,
    required this.totalCostUsd,
    required this.promptTokens,
    required this.completionTokens,
    required this.cacheHitTokens,
    required this.cacheMissTokens,
    required this.reasoningTokens,
  });

  final CostPeriod period;
  final List<CostTurnRecord> turns;
  final List<CostDayBucket> days;
  final List<CostSessionBucket> sessions;
  final double totalCostUsd;
  final int promptTokens;
  final int completionTokens;
  final int cacheHitTokens;
  final int cacheMissTokens;
  final int reasoningTokens;

  int get turnCount => turns.length;
  int get totalTokens => promptTokens + completionTokens;
  bool get isEmpty => turns.isEmpty;

  static const empty = CostLedgerSummary(
    period: CostPeriod.days30,
    turns: [],
    days: [],
    sessions: [],
    totalCostUsd: 0,
    promptTokens: 0,
    completionTokens: 0,
    cacheHitTokens: 0,
    cacheMissTokens: 0,
    reasoningTokens: 0,
  );
}

/// Aggregates local chat history into a cost dashboard snapshot.
///
/// Counts every assistant message that carries [TokenUsage], including
/// regenerated branches — that matches actual API spend, not just the
/// currently visible leaf.
abstract final class CostLedger {
  static CostLedgerSummary aggregate(
    List<ChatSession> sessions, {
    CostPeriod period = CostPeriod.days30,
    DateTime? now,
  }) {
    final clock = now ?? DateTime.now();
    final start = period.startOf(clock);
    final turns = <CostTurnRecord>[];

    for (final session in sessions) {
      final title = session.title.trim().isEmpty ? '未命名会话' : session.title;
      for (final message in session.messages) {
        if (message.role != ChatRole.assistant) continue;
        final usage = message.usage;
        if (usage == null) continue;
        if (message.status != MessageStatus.completed &&
            message.status != MessageStatus.cancelled) {
          continue;
        }
        final at = message.createdAt.toLocal();
        if (start != null && at.isBefore(start)) continue;

        final cost = usage.estimatedCostUsd ??
            DeepSeekPricing.costUsdForUsage(usage, at: message.createdAt);
        turns.add(
          CostTurnRecord(
            sessionId: session.id,
            sessionTitle: title,
            messageId: message.id,
            createdAt: at,
            usage: usage,
            costUsd: cost,
            deepThink: message.deepThink,
            webSearch: message.webSearch,
          ),
        );
      }
    }

    turns.sort((a, b) => b.createdAt.compareTo(a.createdAt));

    var totalCost = 0.0;
    var prompt = 0;
    var completion = 0;
    var cacheHit = 0;
    var cacheMiss = 0;
    var reasoning = 0;

    final dayMap = <DateTime, _MutableDay>{};
    final sessionMap = <String, _MutableSession>{};

    for (final turn in turns) {
      totalCost += turn.costUsd;
      prompt += turn.usage.promptTokens;
      completion += turn.usage.completionTokens;
      cacheHit += turn.usage.promptCacheHitTokens;
      cacheMiss += turn.usage.promptCacheMissTokens;
      reasoning += turn.usage.reasoningTokens;

      final dayKey = DateTime(
        turn.createdAt.year,
        turn.createdAt.month,
        turn.createdAt.day,
      );
      final day = dayMap.putIfAbsent(dayKey, () => _MutableDay(dayKey));
      day.costUsd += turn.costUsd;
      day.promptTokens += turn.usage.promptTokens;
      day.completionTokens += turn.usage.completionTokens;
      day.turns += 1;

      final session = sessionMap.putIfAbsent(
        turn.sessionId,
        () => _MutableSession(turn.sessionId, turn.sessionTitle),
      );
      session.costUsd += turn.costUsd;
      session.promptTokens += turn.usage.promptTokens;
      session.completionTokens += turn.usage.completionTokens;
      session.turns += 1;
      if (turn.createdAt.isAfter(session.lastAt)) {
        session.lastAt = turn.createdAt;
        session.title = turn.sessionTitle;
      }
    }

    final days = dayMap.values
        .map(
          (d) => CostDayBucket(
            day: d.day,
            costUsd: d.costUsd,
            promptTokens: d.promptTokens,
            completionTokens: d.completionTokens,
            turns: d.turns,
          ),
        )
        .toList()
      ..sort((a, b) => a.day.compareTo(b.day));

    final sessionBuckets = sessionMap.values
        .map(
          (s) => CostSessionBucket(
            sessionId: s.sessionId,
            title: s.title,
            costUsd: s.costUsd,
            promptTokens: s.promptTokens,
            completionTokens: s.completionTokens,
            turns: s.turns,
            lastAt: s.lastAt,
          ),
        )
        .toList()
      ..sort((a, b) => b.costUsd.compareTo(a.costUsd));

    return CostLedgerSummary(
      period: period,
      turns: turns,
      days: days,
      sessions: sessionBuckets,
      totalCostUsd: totalCost,
      promptTokens: prompt,
      completionTokens: completion,
      cacheHitTokens: cacheHit,
      cacheMissTokens: cacheMiss,
      reasoningTokens: reasoning,
    );
  }
}

class _MutableDay {
  _MutableDay(this.day);
  final DateTime day;
  double costUsd = 0;
  int promptTokens = 0;
  int completionTokens = 0;
  int turns = 0;
}

class _MutableSession {
  _MutableSession(this.sessionId, this.title)
      : lastAt = DateTime.fromMillisecondsSinceEpoch(0);
  final String sessionId;
  String title;
  double costUsd = 0;
  int promptTokens = 0;
  int completionTokens = 0;
  int turns = 0;
  DateTime lastAt;
}
