import 'chat_attachment.dart';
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

  bool get isUser => role == ChatRole.user;
  bool get isAssistant => role == ChatRole.assistant;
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
    bool clearError = false,
    bool clearParent = false,
    bool clearSearchActivity = false,
    bool clearServerToolCalls = false,
  }) {
    return ChatMessage(
      id: id ?? this.id,
      parentId: clearParent ? null : (parentId ?? this.parentId),
      role: role ?? this.role,
      content: content ?? this.content,
      createdAt: createdAt ?? this.createdAt,
      status: status ?? this.status,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      reasoningContent: reasoningContent ?? this.reasoningContent,
      attachments: attachments ?? this.attachments,
      sources: sources ?? this.sources,
      citations: citations ?? this.citations,
      serverToolCalls: clearServerToolCalls
          ? null
          : (serverToolCalls ?? this.serverToolCalls),
      searchActivity: clearSearchActivity
          ? null
          : (searchActivity ?? this.searchActivity),
    );
  }

  /// OpenAI / DeepSeek chat message payload (string or multimodal parts).
  Map<String, dynamic> toApiJson() {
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
    );
  }
}
