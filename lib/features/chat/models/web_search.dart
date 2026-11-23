/// One web / image hit returned by DeepSeek `deepseek_web_search`.
class WebSource {
  const WebSource({
    required this.url,
    this.title,
    this.snippet,
    this.siteName,
    this.siteIcon,
    this.publishedAt,
  });

  final String url;
  final String? title;
  final String? snippet;
  final String? siteName;
  final String? siteIcon;
  final String? publishedAt;

  String get displayTitle {
    final t = title?.trim();
    if (t != null && t.isNotEmpty) return t;
    final host = Uri.tryParse(url)?.host;
    if (host != null && host.isNotEmpty) return host;
    return url;
  }

  factory WebSource.fromJson(Map<String, dynamic> json) {
    return WebSource(
      url: json['url']?.toString() ?? '',
      title: json['title']?.toString(),
      snippet: json['snippet']?.toString(),
      siteName: json['site_name']?.toString(),
      siteIcon: json['site_icon']?.toString(),
      publishedAt: json['published_at']?.toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'url': url,
        'title': title,
        'snippet': snippet,
        'site_name': siteName,
        'site_icon': siteIcon,
        'published_at': publishedAt,
      };
}

/// Inline citation span from Chat Completions `message.annotations`.
class UrlCitation {
  const UrlCitation({
    required this.url,
    this.title,
    this.startIndex,
    this.endIndex,
  });

  final String url;
  final String? title;
  final int? startIndex;
  final int? endIndex;

  factory UrlCitation.fromAnnotation(Map<String, dynamic> json) {
    final nested = json['url_citation'];
    final Map<String, dynamic> cite;
    if (nested is Map<String, dynamic>) {
      cite = nested;
    } else if (nested is Map) {
      cite = Map<String, dynamic>.from(nested);
    } else {
      cite = json;
    }
    return UrlCitation(
      url: cite['url']?.toString() ?? '',
      title: cite['title']?.toString(),
      startIndex: (cite['start_index'] as num?)?.toInt(),
      endIndex: (cite['end_index'] as num?)?.toInt(),
    );
  }

  Map<String, dynamic> toJson() => {
        'url': url,
        'title': title,
        'start_index': startIndex,
        'end_index': endIndex,
      };

  factory UrlCitation.fromJson(Map<String, dynamic> json) {
    return UrlCitation(
      url: json['url']?.toString() ?? '',
      title: json['title']?.toString(),
      startIndex: (json['start_index'] as num?)?.toInt(),
      endIndex: (json['end_index'] as num?)?.toInt(),
    );
  }
}

/// Live / completed server-tool activity for UI (search, open page, …).
class SearchActivity {
  const SearchActivity({
    required this.label,
    this.queries = const [],
    this.inProgress = true,
  });

  final String label;
  final List<String> queries;
  final bool inProgress;

  SearchActivity copyWith({
    String? label,
    List<String>? queries,
    bool? inProgress,
  }) {
    return SearchActivity(
      label: label ?? this.label,
      queries: queries ?? this.queries,
      inProgress: inProgress ?? this.inProgress,
    );
  }

  Map<String, dynamic> toJson() => {
        'label': label,
        'queries': queries,
        'inProgress': inProgress,
      };

  factory SearchActivity.fromJson(Map<String, dynamic> json) {
    return SearchActivity(
      label: json['label']?.toString() ?? '',
      queries: (json['queries'] as List<dynamic>? ?? [])
          .map((e) => e.toString())
          .toList(),
      inProgress: json['inProgress'] == true,
    );
  }
}

/// Collect unique [WebSource]s from Chat Completions `server_tool_calls`.
List<WebSource> sourcesFromServerToolCalls(List<dynamic>? raw) {
  if (raw == null || raw.isEmpty) return const [];
  final seen = <String>{};
  final out = <WebSource>[];

  for (final step in raw) {
    if (step is! Map) continue;
    final calls = step['calls'];
    if (calls is! List) continue;
    for (final call in calls) {
      if (call is! Map) continue;
      final sources = call['sources'];
      if (sources is List) {
        for (final item in sources) {
          if (item is! Map) continue;
          final src = WebSource.fromJson(Map<String, dynamic>.from(item));
          if (src.url.isEmpty || !seen.add(src.url)) continue;
          out.add(src);
        }
      }
      final page = call['page'];
      if (page is Map) {
        final src = WebSource.fromJson(Map<String, dynamic>.from(page));
        if (src.url.isNotEmpty && seen.add(src.url)) {
          out.add(src);
        }
      }
    }
  }
  return out;
}

String? activityLabelFromToolEvent(Map<String, dynamic> event) {
  final type = event['type']?.toString();
  if (type != 'call_started' && type != 'call_completed') return null;

  final callRaw = event['call'];
  if (callRaw is! Map) return null;
  final call = Map<String, dynamic>.from(callRaw);
  final actionRaw = call['action'];
  final Map<String, dynamic> action = actionRaw is Map
      ? Map<String, dynamic>.from(actionRaw)
      : const {};
  final actionType = action['type']?.toString() ?? call['kind']?.toString();

  switch (actionType) {
    case 'search':
      final queries = (action['queries'] as List<dynamic>? ?? [])
          .map((e) => e.toString())
          .where((e) => e.isNotEmpty)
          .toList();
      if (queries.isEmpty) {
        return type == 'call_started' ? '正在联网搜索…' : '搜索完成';
      }
      final joined = queries.take(3).join('、');
      return type == 'call_started' ? '正在搜索：$joined' : '已搜索：$joined';
    case 'open_page':
      final url = action['url']?.toString() ?? '';
      return type == 'call_started'
          ? (url.isEmpty ? '正在打开网页…' : '正在打开：$url')
          : '已打开网页';
    case 'find_in_page':
      final pattern = action['pattern']?.toString() ?? '';
      return type == 'call_started'
          ? (pattern.isEmpty ? '正在页内查找…' : '正在查找：$pattern')
          : '页内查找完成';
    case 'read_link':
      final url = action['url']?.toString() ?? '';
      return type == 'call_started'
          ? (url.isEmpty ? '正在阅读链接…' : '正在阅读：$url')
          : '链接阅读完成';
    default:
      return type == 'call_started' ? '正在调用联网工具…' : '联网工具完成';
  }
}

List<String> queriesFromToolEvent(Map<String, dynamic> event) {
  final callRaw = event['call'];
  if (callRaw is! Map) return const [];
  final actionRaw = callRaw['action'];
  if (actionRaw is! Map) return const [];
  return (actionRaw['queries'] as List<dynamic>? ?? [])
      .map((e) => e.toString())
      .where((e) => e.isNotEmpty)
      .toList();
}
