import 'chat_attachment.dart';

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

  bool get isUser => role == ChatRole.user;
  bool get isAssistant => role == ChatRole.assistant;
  bool get isStreaming => status == MessageStatus.streaming;
  bool get hasError => status == MessageStatus.error;
  bool get hasAttachments => attachments.isNotEmpty;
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
    bool clearError = false,
    bool clearParent = false,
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
    );
  }

  /// OpenAI / DeepSeek chat message payload (string or multimodal parts).
  Map<String, dynamic> toApiJson() {
    if (!hasAttachments) {
      return {
        'role': role.name,
        'content': content,
      };
    }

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
      return {
        'role': role.name,
        'content': content.isEmpty ? '请查看附件并回答。' : content,
      };
    }

    return {
      'role': role.name,
      'content': parts,
    };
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
      };

  factory ChatMessage.fromJson(Map<String, dynamic> json) {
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
    );
  }
}
