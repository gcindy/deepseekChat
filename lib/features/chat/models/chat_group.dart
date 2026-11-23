/// User-defined conversation folder (ChatGPT / 元宝 style).
class ChatGroup {
  const ChatGroup({
    required this.id,
    required this.name,
    required this.createdAt,
    this.expanded = true,
    this.sortOrder = 0,
  });

  final String id;
  final String name;
  final DateTime createdAt;
  final bool expanded;
  final int sortOrder;

  ChatGroup copyWith({
    String? id,
    String? name,
    DateTime? createdAt,
    bool? expanded,
    int? sortOrder,
  }) {
    return ChatGroup(
      id: id ?? this.id,
      name: name ?? this.name,
      createdAt: createdAt ?? this.createdAt,
      expanded: expanded ?? this.expanded,
      sortOrder: sortOrder ?? this.sortOrder,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'createdAt': createdAt.toIso8601String(),
        'expanded': expanded,
        'sortOrder': sortOrder,
      };

  factory ChatGroup.fromJson(Map<String, dynamic> json) {
    return ChatGroup(
      id: json['id'] as String,
      name: json['name'] as String,
      createdAt: DateTime.parse(json['createdAt'] as String),
      expanded: json['expanded'] as bool? ?? true,
      sortOrder: json['sortOrder'] as int? ?? 0,
    );
  }
}
