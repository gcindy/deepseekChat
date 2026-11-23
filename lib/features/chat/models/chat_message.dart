import 'chat_attachment.dart';
import 'token_usage.dart';
import 'web_search.dart';

enum ChatRole { user, assistant, system }

enum MessageStatus {
  /// User message queued / assistant placeholder before first token.
  pending,

  /// Assistant is receiving SSE tokens.
  streaming,

  /// Finished successfully.
  completed,

  /// User stopped generation.
  cancelled,

  /// Network / API failure — UI may offer retry.
  error,
}

class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.role,
    required this.content,
    required this.createdAt,
    this.parentId,
    this.status = MessageStatus.completed,
    this.errorMessage,
    this.reasoningContent,
    this.attachments = const [],
    this.sources = const [],
    this.citations = const [],
    this.serverToolCalls,
    this.searchActivity,
    this.deepThink = false,
    this.webSearch = false,
    this.readUrl = false,
    this.excludedFromContext = false,
    this.usage,
    this.coversMessageIds = const [],
    this.summaryExpanded = false,
  });

  final String id;

  /// Parent message id in the conversation tree. `null` = root turn.
  final String? parentId;

  final ChatRole role;
  final String content;
  final DateTime createdAt;
  final MessageStatus status;

  /// Human-readable error for [MessageStatus.error].
  final String? errorMessage;

  /// Optional deep-think / reasoner chain-of-thought (DeepSeek-R1 style).
  final String? reasoningContent;

  /// Multimodal parts attached to a user message.
  final List<ChatAttachment> attachments;

  /// Deduped web sources from `deepseek_web_search` / read-url tools.
  final List<WebSource> sources;

  /// Inline url citations from the final assistant message.
  final List<UrlCitation> citations;

  /// Raw Chat Completions `server_tool_calls` for multi-turn echo.
  final List<Map<String, dynamic>>? serverToolCalls;

  /// Live search / fetch status while streaming (may persist last label).
  final SearchActivity? searchActivity;

  /// Generation flags captured at stream start (needed for resume).
  final bool deepThink;
  final bool webSearch;
  final bool readUrl;

  /// Still visible in the transcript, but omitted from API `messages`.
  final bool excludedFromContext;

  /// Token usage for this assistant turn.
  final TokenUsage? usage;

  /// Ids folded into this summary node.
  final List<String> coversMessageIds;

  final bool summaryExpanded;

  bool get isUser => role == ChatRole.user;
  bool get isAssistant => role == ChatRole.assistant;
  bool get isSummary => coversMessageIds.isNotEmpty;
  bool get isStreaming => status == MessageStatus.streaming;
  bool get hasError => status == MessageStatus.error;
  bool get hasAttachments => attachments.isNotEmpty;
  bool get hasSources => sources.isNotEmpty;
  bool get canRetry =>
      role == ChatRole.assistant && status == MessageStatus.error;

  ChatMessage copyWith({
    String? id,
    String? parentId,
    ChatRole? role,
    String? content,
    DateTime? createdAt,
    MessageStatus? status,
    String? errorMessage,
    String? reasoningContent,
    List<ChatAttachment>? attachments,
    List<WebSource>? sources,
    List<UrlCitation>? citations,
    List<Map<String, dynamic>>? serverToolCalls,
    SearchActivity? searchActivity,
    bool? deepThink,
    bool? webSearch,
    bool? readUrl,
    bool? excludedFromContext,
    TokenUsage? usage,
    List<String>? coversMessageIds,
    bool? summaryExpanded,
    bool clearError = false,
    bool clearParent = false,
    bool clearSearchActivity = false,
    bool clearServerToolCalls = false,
    bool clearReasoning = false,
    bool clearUsage = false,
  }) {
    return ChatMessage(
      id: id ?? this.id,
      parentId: clearParent ? null : (parentId ?? this.parentId),
      role: role ?? this.role,
      content: content ?? this.content,
      createdAt: createdAt ?? this.createdAt,
      status: status ?? this.status,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      reasoningContent: clearReasoning
          ? null
          : (reasoningContent ?? this.reasoningContent),
      attachments: attachments ?? this.attachments,
      sources: sources ?? this.sources,
      citations: citations ?? this.citations,
      serverToolCalls: clearServerToolCalls
          ? null
          : (serverToolCalls ?? this.serverToolCalls),
      searchActivity: clearSearchActivity
          ? null
          : (searchActivity ?? this.searchActivity),
      deepThink: deepThink ?? this.deepThink,
      webSearch: webSearch ?? this.webSearch,
      readUrl: readUrl ?? this.readUrl,
      excludedFromContext: excludedFromContext ?? this.excludedFromContext,
      usage: clearUsage ? null : (usage ?? this.usage),
      coversMessageIds: coversMessageIds ?? this.coversMessageIds,
      summaryExpanded: summaryExpanded ?? this.summaryExpanded,
    );
  }

  /// OpenAI / DeepSeek chat message payload (string or multimodal parts).
  ///
  /// When [asPrefix] is true, marks this assistant message for Beta
  /// chat-prefix continuation (`prefix: true`).
  Map<String, dynamic> toApiJson({bool asPrefix = false}) {
    if (isSummary) {
      return {
        'role': 'user',
        'content': '【对话摘要 — 以下为更早轮次的压缩结果，请据此继续】\n$content',
      };
    }

    final Map<String, dynamic> payload;
    if (!hasAttachments) {
      payload = {
        'role': role.name,
        'content': content,
      };
    } else {
      final parts = <Map<String, dynamic>>[
        for (final attachment in attachments)
          if (attachment.canSend) attachment.toContentPart(),
        if (content.trim().isNotEmpty)
          {
            'type': 'text',
            'text': content,
          },
      ];

      // DeepSeek requires at least one content part.
      if (parts.isEmpty) {
        payload = {
          'role': role.name,
          'content': content.isEmpty ? '请查看附件并回答。' : content,
        };
      } else {
        payload = {
          'role': role.name,
          'content': parts,
        };
      }
    }

    if (isAssistant) {
      if (reasoningContent != null && reasoningContent!.isNotEmpty) {
        payload['reasoning_content'] = reasoningContent;
      }
      if (serverToolCalls != null && serverToolCalls!.isNotEmpty) {
        payload['server_tool_calls'] = serverToolCalls;
      }
      if (asPrefix) {
        payload['prefix'] = true;
        // Prefix completion requires an assistant content field (may be empty
        // when only reasoning_content has been streamed so far).
        payload.putIfAbsent('content', () => content);
      }
    }

    return payload;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'parentId': parentId,
        'role': role.name,
        'content': content,
        'createdAt': createdAt.toIso8601String(),
        'status': status.name,
        'errorMessage': errorMessage,
        'reasoningContent': reasoningContent,
        'attachments': attachments.map((a) => a.toJson()).toList(),
        'sources': sources.map((s) => s.toJson()).toList(),
        'citations': citations.map((c) => c.toJson()).toList(),
        if (serverToolCalls != null) 'serverToolCalls': serverToolCalls,
        if (searchActivity != null) 'searchActivity': searchActivity!.toJson(),
        'deepThink': deepThink,
        'webSearch': webSearch,
        'readUrl': readUrl,
        'excludedFromContext': excludedFromContext,
        if (usage != null) 'usage': usage!.toJson(),
        if (coversMessageIds.isNotEmpty) 'coversMessageIds': coversMessageIds,
        if (summaryExpanded) 'summaryExpanded': summaryExpanded,
      };

  factory ChatMessage.fromJson(Map<String, dynamic> json) {
    List<Map<String, dynamic>>? toolCalls;
    final rawCalls = json['serverToolCalls'];
    if (rawCalls is List) {
      toolCalls = [
        for (final item in rawCalls)
          if (item is Map) Map<String, dynamic>.from(item),
      ];
    }

    SearchActivity? activity;
    final rawActivity = json['searchActivity'];
    if (rawActivity is Map) {
      activity = SearchActivity.fromJson(Map<String, dynamic>.from(rawActivity));
    }

    return ChatMessage(
      id: json['id'] as String,
      parentId: json['parentId'] as String?,
      role: ChatRole.values.byName(json['role'] as String),
      content: json['content'] as String? ?? '',
      createdAt: DateTime.parse(json['createdAt'] as String),
      status: MessageStatus.values.byName(
        json['status'] as String? ?? MessageStatus.completed.name,
      ),
      errorMessage: json['errorMessage'] as String?,
      reasoningContent: json['reasoningContent'] as String?,
      attachments: (json['attachments'] as List<dynamic>? ?? [])
          .map((e) => ChatAttachment.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
      sources: (json['sources'] as List<dynamic>? ?? [])
          .map((e) => WebSource.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
      citations: (json['citations'] as List<dynamic>? ?? [])
          .map((e) => UrlCitation.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
      serverToolCalls: toolCalls,
      searchActivity: activity,
      deepThink: json['deepThink'] as bool? ?? false,
      webSearch: json['webSearch'] as bool? ?? false,
      readUrl: json['readUrl'] as bool? ?? false,
      excludedFromContext: json['excludedFromContext'] as bool? ?? false,
      usage: () {
        final raw = json['usage'];
        if (raw is Map) {
          return TokenUsage.fromJson(Map<String, dynamic>.from(raw));
        }
        return null;
      }(),
      coversMessageIds: (json['coversMessageIds'] as List<dynamic>? ?? [])
          .map((e) => e.toString())
          .toList(),
      summaryExpanded: json['summaryExpanded'] as bool? ?? false,
    );
  }
}
