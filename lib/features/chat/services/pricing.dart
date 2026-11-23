import '../models/chat_attachment.dart';
import '../models/chat_message.dart';
import '../models/token_usage.dart';
import '../../../core/constants/api_constants.dart';

abstract final class DeepSeekPricing {
  static const double usdToCny = 7.2;
  static const double flashCacheHitOffPeak = 0.003;
  static const double flashCacheHitPeak = 0.006;
  static const double flashCacheMissOffPeak = 0.15;
  static const double flashCacheMissPeak = 0.3;
  static const double flashOutputOffPeak = 0.6;
  static const double flashOutputPeak = 1.2;

  static bool isPeak([DateTime? now]) {
    final utc = (now ?? DateTime.now()).toUtc();
    if (utc.weekday == DateTime.saturday || utc.weekday == DateTime.sunday) {
      return false;
    }
    final minutes = utc.hour * 60 + utc.minute;
    final inEarly = minutes >= 60 && minutes < 240;
    final inLate = minutes >= 360 && minutes < 600;
    return inEarly || inLate;
  }

  static double costUsdForUsage(TokenUsage usage, {DateTime? at}) {
    final peak = isPeak(at);
    final hitRate = peak ? flashCacheHitPeak : flashCacheHitOffPeak;
    final missRate = peak ? flashCacheMissPeak : flashCacheMissOffPeak;
    final outRate = peak ? flashOutputPeak : flashOutputOffPeak;
    final hit = usage.promptCacheHitTokens;
    final miss = usage.promptCacheMissTokens > 0
        ? usage.promptCacheMissTokens
        : (usage.promptTokens - hit).clamp(0, usage.promptTokens);
    return hit * hitRate / 1e6 +
        miss * missRate / 1e6 +
        usage.completionTokens * outRate / 1e6;
  }

  static int estimateTokens(String text) {
    if (text.isEmpty) return 0;
    var cjk = 0;
    var other = 0;
    for (final unit in text.runes) {
      if (_isCjk(unit)) {
        cjk++;
      } else if (unit > 32) {
        other++;
      }
    }
    return ((cjk / 1.5) + (other / 4)).ceil().clamp(1, 1 << 30);
  }

  static bool _isCjk(int code) {
    return (code >= 0x4E00 && code <= 0x9FFF) ||
        (code >= 0x3400 && code <= 0x4DBF) ||
        (code >= 0x3040 && code <= 0x30FF) ||
        (code >= 0xAC00 && code <= 0xD7AF);
  }

  static CostEstimate estimateTurn({
    required List<ChatMessage> history,
    required String draftText,
    required List<ChatAttachment> attachments,
    required bool deepThink,
    required bool webSearch,
    required bool readUrl,
  }) {
    final historyText = StringBuffer();
    for (final m in history) {
      if (m.excludedFromContext || m.status == MessageStatus.error) continue;
      if (m.role == ChatRole.system) continue;
      historyText.write(m.content);
      historyText.write(m.reasoningContent ?? '');
    }
    historyText.write(draftText);
    var inputTokens = estimateTokens(historyText.toString());
    inputTokens += attachments.where((a) => a.canSend).length * 1000;
    final outLow = deepThink ? 400 : 200;
    final outHigh = deepThink
        ? (webSearch || readUrl ? 6000 : 3500)
        : (webSearch || readUrl ? 2500 : 1200);
    final peak = isPeak();
    final missRate = peak ? flashCacheMissPeak : flashCacheMissOffPeak;
    final outRate = peak ? flashOutputPeak : flashOutputOffPeak;
    final lowUsd = inputTokens * missRate / 1e6 + outLow * outRate / 1e6;
    final highUsd = inputTokens * missRate / 1e6 + outHigh * outRate / 1e6;
    final model = (attachments.any((a) => a.canSend) || webSearch || readUrl)
        ? ApiConstants.modelFlash
        : (deepThink ? ApiConstants.modelReasoner : ApiConstants.modelChat);
    return CostEstimate(
      inputTokens: inputTokens,
      outputTokensLow: outLow,
      outputTokensHigh: outHigh,
      usdLow: lowUsd,
      usdHigh: highUsd,
      webToolsInflate: webSearch || readUrl,
      model: model,
    );
  }

  static String formatUsd(double usd) {
    if (usd < 0.0001) return '<\$0.0001';
    if (usd < 0.01) return '\$${usd.toStringAsFixed(4)}';
    if (usd < 1) return '\$${usd.toStringAsFixed(3)}';
    return '\$${usd.toStringAsFixed(2)}';
  }

  static String formatCny(double usd) {
    final cny = usd * usdToCny;
    if (cny < 0.001) return '<¥0.001';
    if (cny < 0.01) return '¥${cny.toStringAsFixed(3)}';
    if (cny < 1) return '¥${cny.toStringAsFixed(2)}';
    return '¥${cny.toStringAsFixed(2)}';
  }

  static String formatUsdRange(double low, double high) {
    if ((high - low).abs() < 1e-9) return formatUsd(low);
    return '${formatUsd(low)}–${formatUsd(high)}';
  }

  static String formatCnyRange(double low, double high) {
    if ((high - low).abs() < 1e-9) return formatCny(low);
    return '${formatCny(low)}–${formatCny(high)}';
  }
}

class CostEstimate {
  const CostEstimate({
    required this.inputTokens,
    required this.outputTokensLow,
    required this.outputTokensHigh,
    required this.usdLow,
    required this.usdHigh,
    required this.webToolsInflate,
    required this.model,
  });

  final int inputTokens;
  final int outputTokensLow;
  final int outputTokensHigh;
  final double usdLow;
  final double usdHigh;
  final bool webToolsInflate;
  final String model;

  String get shortLabel {
    final range = DeepSeekPricing.formatCnyRange(usdLow, usdHigh);
    if (webToolsInflate) return '约 $range（含网页上下文）';
    return '约 $range';
  }
}
