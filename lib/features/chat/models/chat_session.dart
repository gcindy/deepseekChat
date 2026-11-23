import 'chat_message.dart';
import 'message_tree.dart';

class ChatSession {
  const ChatSession({
    required this.id,
    required this.title,
    required this.createdAt,
    required this.updatedAt,
    this.messages = const [],
    this.activeLeafId,
    this.pinned = false,
    this.groupId,
    this.titleLocked = false,
  });

  final String id;
  final String title;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Full message tree (all branches), flat list with [ChatMessage.parentId].
  final List<ChatMessage> messages;

  /// Tip of the currently visible branch. Null when empty.
  final String? activeLeafId;

  final bool pinned;

  /// Optional folder id (ChatGPT / 元宝 style grouping).
  final String? groupId;

  /// When false, the next first-turn completion may request a model title
  /// (`title.enabled`) and overwrite the provisional title. Set true after
  /// auto-title / fallback / manual rename.
  final bool titleLocked;

  bool get isEmpty => messages.isEmpty;

  /// Visible transcript for the active branch (root → leaf).
  List<ChatMessage> get visibleMessages {
    final leaf = MessageTree.resolveLeafId(messages, activeLeafId);
    return MessageTree.pathToLeaf(messages, leaf);
  }

  ChatSession copyWith({
    String? id,
    String? title,
    DateTime? createdAt,
    DateTime? updatedAt,
    List<ChatMessage>? messages,
    String? activeLeafId,
    bool? pinned,
    String? groupId,
    bool? titleLocked,
    bool clearGroup = false,
    bool clearActiveLeaf = false,
  }) {
    return ChatSession(
      id: id ?? this.id,
      title: title ?? this.title,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      messages: messages ?? this.messages,
      activeLeafId: clearActiveLeaf
          ? null
          : (activeLeafId ?? this.activeLeafId),
      pinned: pinned ?? this.pinned,
      groupId: clearGroup ? null : (groupId ?? this.groupId),
      titleLocked: titleLocked ?? this.titleLocked,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
        'messages': messages.map((m) => m.toJson()).toList(),
        'activeLeafId': activeLeafId,
        'pinned': pinned,
        'titleLocked': titleLocked,
        if (groupId != null) 'groupId': groupId,
      };

  factory ChatSession.fromJson(Map<String, dynamic> json) {
    final rawMessages = (json['messages'] as List<dynamic>? ?? [])
        .map((e) => ChatMessage.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();

    // Legacy sessions stored a linear list without parentId — link them.
    final needsLink = rawMessages.length > 1 &&
        rawMessages.every((m) => m.parentId == null);
    final messages =
        needsLink ? MessageTree.linkLinear(rawMessages) : rawMessages;

    final leaf = json['activeLeafId'] as String? ??
        MessageTree.resolveLeafId(messages, null);

    return ChatSession(
      id: json['id'] as String,
      title: json['title'] as String,
      createdAt: DateTime.parse(json['createdAt'] as String),
      updatedAt: DateTime.parse(json['updatedAt'] as String),
      messages: messages,
      activeLeafId: leaf,
      pinned: json['pinned'] as bool? ?? false,
      groupId: json['groupId'] as String?,
      // Legacy: lock used/titled sessions; keep empty「新对话」unlocked for auto-title.
      titleLocked: json['titleLocked'] as bool? ??
          (messages.isNotEmpty ||
              (json['title'] as String? ?? '新对话') != '新对话'),
    );
  }
}
