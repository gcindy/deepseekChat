import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/pricing.dart';
import 'attachment_provider.dart';
import 'chat_provider.dart';
import 'composer_provider.dart';
import 'settings_provider.dart';

final costEstimateProvider = Provider<CostEstimate?>((ref) {
  final show = ref.watch(settingsProvider.select((s) => s.showCostEstimate));
  if (!show) return null;
  final composer = ref.watch(composerProvider);
  final attachments = ref.watch(attachmentProvider);
  final session = ref.watch(chatProvider.select((s) => s.activeSession));
  final history = session?.visibleMessages ?? const [];
  final hasDraft = composer.hasText || attachments.items.any((a) => a.canSend);
  if (!hasDraft) return null;
  return DeepSeekPricing.estimateTurn(
    history: history,
    draftText: composer.text,
    attachments: attachments.items,
    deepThink: composer.deepThinkEnabled,
    webSearch: composer.webSearchEnabled,
    readUrl: composer.readUrlEnabled,
  );
});
