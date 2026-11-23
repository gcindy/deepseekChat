/// Token + tool usage from a Chat Completions `usage` object.
class TokenUsage {
  const TokenUsage({
    required this.promptTokens,
    required this.completionTokens,
    required this.totalTokens,
    this.promptCacheHitTokens = 0,
    this.promptCacheMissTokens = 0,
    this.reasoningTokens = 0,
    this.safetyTokens = 0,
    this.estimatedCostUsd,
  });

  final int promptTokens;
  final int completionTokens;
  final int totalTokens;
  final int promptCacheHitTokens;
  final int promptCacheMissTokens;
  final int reasoningTokens;
  final int safetyTokens;
  final double? estimatedCostUsd;

  TokenUsage copyWith({double? estimatedCostUsd}) {
    return TokenUsage(
      promptTokens: promptTokens,
      completionTokens: completionTokens,
      totalTokens: totalTokens,
      promptCacheHitTokens: promptCacheHitTokens,
      promptCacheMissTokens: promptCacheMissTokens,
      reasoningTokens: reasoningTokens,
      safetyTokens: safetyTokens,
      estimatedCostUsd: estimatedCostUsd ?? this.estimatedCostUsd,
    );
  }

  Map<String, dynamic> toJson() => {
        'promptTokens': promptTokens,
        'completionTokens': completionTokens,
        'totalTokens': totalTokens,
        'promptCacheHitTokens': promptCacheHitTokens,
        'promptCacheMissTokens': promptCacheMissTokens,
        'reasoningTokens': reasoningTokens,
        'safetyTokens': safetyTokens,
        if (estimatedCostUsd != null) 'estimatedCostUsd': estimatedCostUsd,
      };

  factory TokenUsage.fromJson(Map<String, dynamic> json) {
    return TokenUsage(
      promptTokens: _asInt(json['promptTokens']),
      completionTokens: _asInt(json['completionTokens']),
      totalTokens: _asInt(json['totalTokens']),
      promptCacheHitTokens: _asInt(json['promptCacheHitTokens']),
      promptCacheMissTokens: _asInt(json['promptCacheMissTokens']),
      reasoningTokens: _asInt(json['reasoningTokens']),
      safetyTokens: _asInt(json['safetyTokens']),
      estimatedCostUsd: (json['estimatedCostUsd'] as num?)?.toDouble(),
    );
  }

  factory TokenUsage.fromApiJson(Map<String, dynamic> json) {
    final details = json['prompt_tokens_details'];
    final completionDetails = json['completion_tokens_details'];
    var cacheHit = _asInt(json['prompt_cache_hit_tokens']);
    var cacheMiss = _asInt(json['prompt_cache_miss_tokens']);
    if (details is Map) {
      final cached = _asInt(details['cached_tokens']);
      if (cacheHit == 0 && cached > 0) cacheHit = cached;
    }
    final prompt = _asInt(json['prompt_tokens']);
    if (cacheMiss == 0 && prompt > 0) {
      cacheMiss = (prompt - cacheHit).clamp(0, prompt);
    }
    return TokenUsage(
      promptTokens: prompt,
      completionTokens: _asInt(json['completion_tokens']),
      totalTokens: _asInt(json['total_tokens']),
      promptCacheHitTokens: cacheHit,
      promptCacheMissTokens: cacheMiss,
      reasoningTokens: completionDetails is Map
          ? _asInt(completionDetails['reasoning_tokens'])
          : 0,
      safetyTokens: completionDetails is Map
          ? _asInt(completionDetails['safety_tokens'])
          : 0,
    );
  }

  static int _asInt(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }
}
