import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/cost_ledger.dart';
import 'chat_provider.dart';

final costPeriodProvider = NotifierProvider<CostPeriodNotifier, CostPeriod>(
  CostPeriodNotifier.new,
);

class CostPeriodNotifier extends Notifier<CostPeriod> {
  @override
  CostPeriod build() => CostPeriod.days30;

  void setPeriod(CostPeriod period) => state = period;
}

/// Local cost dashboard derived from persisted chat [TokenUsage].
final costLedgerProvider = Provider<CostLedgerSummary>((ref) {
  final sessions = ref.watch(chatProvider.select((s) => s.sessions));
  final period = ref.watch(costPeriodProvider);
  return CostLedger.aggregate(sessions, period: period);
});
