import 'chat_message.dart';

/// Tree helpers for ChatGPT-style conversation branching.
///
/// Messages are stored flat with [ChatMessage.parentId]. The visible transcript
/// is the path from root to [activeLeafId]. Siblings share the same parent.
abstract final class MessageTree {
  /// Migrate a legacy linear transcript into a parent-linked chain.
  static List<ChatMessage> linkLinear(List<ChatMessage> messages) {
    if (messages.isEmpty) return messages;
    final linked = <ChatMessage>[];
    String? prevId;
    for (final message in messages) {
      linked.add(
        message.parentId == null && prevId != null
            ? message.copyWith(parentId: prevId)
            : message,
      );
      prevId = message.id;
    }
    return linked;
  }

  static List<ChatMessage> childrenOf(
    List<ChatMessage> all,
    String? parentId,
  ) {
    final kids = all.where((m) => m.parentId == parentId).toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return kids;
  }

  static List<ChatMessage> siblingsOf(
    List<ChatMessage> all,
    ChatMessage message,
  ) {
    return childrenOf(all, message.parentId);
  }

  static ChatMessage? byId(List<ChatMessage> all, String? id) {
    if (id == null) return null;
    for (final message in all) {
      if (message.id == id) return message;
    }
    return null;
  }

  /// Path from root → leaf (inclusive). Empty if leaf missing.
  static List<ChatMessage> pathToLeaf(
    List<ChatMessage> all,
    String? leafId,
  ) {
    if (leafId == null || all.isEmpty) return const [];
    final byIdMap = {for (final m in all) m.id: m};
    if (!byIdMap.containsKey(leafId)) {
      // Fallback: deepest / latest message as leaf.
      return pathToLeaf(all, resolveLeafId(all, null));
    }

    final path = <ChatMessage>[];
    var current = byIdMap[leafId];
    final seen = <String>{};
    while (current != null && seen.add(current.id)) {
      path.add(current);
      current = current.parentId == null ? null : byIdMap[current.parentId];
    }
    return path.reversed.toList();
  }

  /// Prefer explicit leaf; otherwise follow the newest child at each step.
  static String? resolveLeafId(List<ChatMessage> all, String? preferredLeafId) {
    if (all.isEmpty) return null;
    if (preferredLeafId != null && all.any((m) => m.id == preferredLeafId)) {
      return preferredLeafId;
    }

    // Start from newest root, walk newest children until a leaf.
    final roots = childrenOf(all, null);
    if (roots.isEmpty) {
      // Broken tree — treat as linear by createdAt.
      final sorted = [...all]..sort((a, b) => a.createdAt.compareTo(b.createdAt));
      return sorted.last.id;
    }

    var current = roots.last;
    while (true) {
      final kids = childrenOf(all, current.id);
      if (kids.isEmpty) return current.id;
      current = kids.last;
    }
  }

  /// Deepest leaf under [nodeId], preferring the newest child at each level.
  static String deepestLeafId(List<ChatMessage> all, String nodeId) {
    var currentId = nodeId;
    while (true) {
      final kids = childrenOf(all, currentId);
      if (kids.isEmpty) return currentId;
      currentId = kids.last.id;
    }
  }

  /// Switch to sibling at [delta] (-1 / +1) relative to [messageId].
  /// Returns the new active leaf id, or null if no sibling move possible.
  static String? switchSiblingLeaf({
    required List<ChatMessage> all,
    required String messageId,
    required int delta,
  }) {
    final message = byId(all, messageId);
    if (message == null) return null;
    final siblings = siblingsOf(all, message);
    if (siblings.length < 2) return null;
    final index = siblings.indexWhere((m) => m.id == messageId);
    if (index < 0) return null;
    final next = index + delta;
    if (next < 0 || next >= siblings.length) return null;
    return deepestLeafId(all, siblings[next].id);
  }

  static ({int index, int total}) siblingPosition(
    List<ChatMessage> all,
    ChatMessage message,
  ) {
    final siblings = siblingsOf(all, message);
    final index = siblings.indexWhere((m) => m.id == message.id);
    return (index: index < 0 ? 0 : index, total: siblings.length);
  }

  /// Copy [path] into a fresh linear chain with new ids (for forking a session).
  static List<ChatMessage> clonePathAsLinear(
    List<ChatMessage> path, {
    required String Function() newId,
  }) {
    final cloned = <ChatMessage>[];
    String? prevId;
    for (final message in path) {
      final id = newId();
      cloned.add(
        message.copyWith(
          id: id,
          parentId: prevId,
          clearParent: prevId == null,
          status: message.isStreaming
              ? MessageStatus.cancelled
              : message.status,
        ),
      );
      prevId = id;
    }
    return cloned;
  }

  /// Ids of [rootId] and every descendant (breadth-first).
  static Set<String> subtreeIds(List<ChatMessage> all, String rootId) {
    if (byId(all, rootId) == null) return const {};
    final ids = <String>{rootId};
    final queue = <String>[rootId];
    while (queue.isNotEmpty) {
      final current = queue.removeAt(0);
      for (final child in childrenOf(all, current)) {
        if (ids.add(child.id)) queue.add(child.id);
      }
    }
    return ids;
  }

  /// Remove [messageId] and all descendants. Re-anchors [activeLeafId] when
  /// the visible tip was deleted (prefer a remaining sibling, else parent).
  static ({List<ChatMessage> messages, String? activeLeafId}) deleteSubtree({
    required List<ChatMessage> all,
    required String messageId,
    required String? activeLeafId,
  }) {
    final target = byId(all, messageId);
    if (target == null) {
      return (messages: all, activeLeafId: activeLeafId);
    }

    final remove = subtreeIds(all, messageId);
    final remaining =
        all.where((m) => !remove.contains(m.id)).toList(growable: false);
    if (remaining.isEmpty) {
      return (messages: remaining, activeLeafId: null);
    }

    final tipGone =
        activeLeafId == null || remove.contains(activeLeafId);
    if (!tipGone && remaining.any((m) => m.id == activeLeafId)) {
      return (messages: remaining, activeLeafId: activeLeafId);
    }

    final parentId = target.parentId;
    if (parentId != null && remaining.any((m) => m.id == parentId)) {
      final siblings = childrenOf(remaining, parentId);
      if (siblings.isNotEmpty) {
        // Prefer the sibling created just before the deleted node.
        var pick = siblings.first;
        for (final sibling in siblings) {
          if (!sibling.createdAt.isAfter(target.createdAt)) {
            pick = sibling;
          }
        }
        return (
          messages: remaining,
          activeLeafId: deepestLeafId(remaining, pick.id),
        );
      }
      return (
        messages: remaining,
        activeLeafId: deepestLeafId(remaining, parentId),
      );
    }

    return (
      messages: remaining,
      activeLeafId: resolveLeafId(remaining, null),
    );
  }
}
