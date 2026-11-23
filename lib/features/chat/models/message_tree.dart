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

  /// Ids covered by any summary node (hidden from the active path / siblings).
  static Set<String> coveredIds(List<ChatMessage> all) {
    final ids = <String>{};
    for (final message in all) {
      if (message.isSummary) ids.addAll(message.coversMessageIds);
    }
    return ids;
  }

  /// Children excluding messages folded into a summary.
  static List<ChatMessage> visibleChildrenOf(
    List<ChatMessage> all,
    String? parentId,
  ) {
    final covered = coveredIds(all);
    if (covered.isEmpty) return childrenOf(all, parentId);
    return childrenOf(all, parentId)
        .where((m) => !covered.contains(m.id))
        .toList(growable: false);
  }

  static List<ChatMessage> siblingsOf(
    List<ChatMessage> all,
    ChatMessage message,
  ) {
    return visibleChildrenOf(all, message.parentId);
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
    final roots = visibleChildrenOf(all, null);
    if (roots.isEmpty) {
      // Broken tree — treat as linear by createdAt.
      final sorted = [...all]..sort((a, b) => a.createdAt.compareTo(b.createdAt));
      return sorted.last.id;
    }

    var current = roots.last;
    while (true) {
      final kids = visibleChildrenOf(all, current.id);
      if (kids.isEmpty) return current.id;
      current = kids.last;
    }
  }

  /// Deepest leaf under [nodeId], preferring the newest child at each level.
  static String deepestLeafId(List<ChatMessage> all, String nodeId) {
    var currentId = nodeId;
    while (true) {
      final kids = visibleChildrenOf(all, currentId);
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
  ///
  /// Summary nodes keep remapped [ChatMessage.coversMessageIds]; covered
  /// originals that are not on [path] are appended as detached nodes so
  /// “展开原文” still works in the forked session.
  static List<ChatMessage> clonePathAsLinear(
    List<ChatMessage> path, {
    required String Function() newId,
    List<ChatMessage> all = const [],
  }) {
    final idMap = <String, String>{};
    final cloned = <ChatMessage>[];
    String? prevId;
    for (final message in path) {
      final id = newId();
      idMap[message.id] = id;
      cloned.add(
        message.copyWith(
          id: id,
          parentId: prevId,
          clearParent: prevId == null,
          status: message.isStreaming
              ? MessageStatus.cancelled
              : message.status,
          coversMessageIds: const [], // filled below after idMap is complete
          summaryExpanded: false,
        ),
      );
      prevId = id;
    }

    // Clone covered originals referenced by summaries on the path.
    if (all.isNotEmpty) {
      final byIdMap = {for (final m in all) m.id: m};
      for (final message in path) {
        if (!message.isSummary) continue;
        for (final coveredId in message.coversMessageIds) {
          if (idMap.containsKey(coveredId)) continue;
          final original = byIdMap[coveredId];
          if (original == null) continue;
          final id = newId();
          idMap[coveredId] = id;
          cloned.add(
            original.copyWith(
              id: id,
              // Detached from the active path; only referenced by summary.
              clearParent: true,
              status: original.isStreaming
                  ? MessageStatus.cancelled
                  : original.status,
              coversMessageIds: const [],
              summaryExpanded: false,
            ),
          );
        }
      }
    }

    // Remap coversMessageIds on cloned summaries.
    for (final original in path) {
      if (!original.isSummary) continue;
      final clonedId = idMap[original.id];
      if (clonedId == null) continue;
      final index = cloned.indexWhere((m) => m.id == clonedId);
      if (index < 0) continue;
      cloned[index] = cloned[index].copyWith(
        coversMessageIds: [
          for (final id in original.coversMessageIds)
            if (idMap[id] != null) idMap[id]!,
        ],
      );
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

  /// Messages on the active path that would be folded by compressing up to
  /// [endMessageId] (from after the last summary, inclusive).
  static List<ChatMessage> compressibleRange({
    required List<ChatMessage> all,
    required String? activeLeafId,
    required String endMessageId,
  }) {
    final path = pathToLeaf(all, activeLeafId);
    final endIdx = path.indexWhere((m) => m.id == endMessageId);
    if (endIdx < 0) return const [];

    var startIdx = 0;
    for (var i = 0; i <= endIdx; i++) {
      if (path[i].isSummary) startIdx = i + 1;
    }
    if (startIdx > endIdx) return const [];
    return path.sublist(startIdx, endIdx + 1);
  }

  static bool canCompressUpTo({
    required List<ChatMessage> all,
    required String? activeLeafId,
    required String endMessageId,
  }) {
    final covered = compressibleRange(
      all: all,
      activeLeafId: activeLeafId,
      endMessageId: endMessageId,
    );
    if (covered.length < 2) return false;
    if (covered.any((m) => m.isStreaming || m.isSummary)) return false;
    return true;
  }

  /// Insert a summary covering path messages up to [endMessageId], and reparent
  /// the next path node onto the summary. Covered originals stay in [all].
  static ({
    List<ChatMessage> messages,
    String? activeLeafId,
    ChatMessage summary,
    List<ChatMessage> covered,
  })? compressUpTo({
    required List<ChatMessage> all,
    required String? activeLeafId,
    required String endMessageId,
    required String summaryId,
    required String summaryContent,
    DateTime? now,
  }) {
    final path = pathToLeaf(all, activeLeafId);
    final endIdx = path.indexWhere((m) => m.id == endMessageId);
    if (endIdx < 0) return null;

    var startIdx = 0;
    for (var i = 0; i <= endIdx; i++) {
      if (path[i].isSummary) startIdx = i + 1;
    }
    if (startIdx > endIdx) return null;

    final covered = path.sublist(startIdx, endIdx + 1);
    if (covered.length < 2) return null;
    if (covered.any((m) => m.isStreaming || m.isSummary)) return null;

    final first = covered.first;
    final summary = ChatMessage(
      id: summaryId,
      parentId: first.parentId,
      role: ChatRole.system,
      content: summaryContent.trim(),
      createdAt: now ?? DateTime.now(),
      status: MessageStatus.completed,
      coversMessageIds: [for (final m in covered) m.id],
    );

    final messages = <ChatMessage>[...all, summary];
    if (endIdx + 1 < path.length) {
      final next = path[endIdx + 1];
      final index = messages.indexWhere((m) => m.id == next.id);
      if (index >= 0) {
        messages[index] = next.copyWith(parentId: summaryId);
      }
    }

    var newLeaf = activeLeafId;
    final coveredIds = {for (final m in covered) m.id};
    if (activeLeafId != null && coveredIds.contains(activeLeafId)) {
      newLeaf = summaryId;
    }

    return (
      messages: messages,
      activeLeafId: newLeaf,
      summary: summary,
      covered: covered,
    );
  }

  /// Remove a summary node and re-attach its children to the last covered id.
  static ({List<ChatMessage> messages, String? activeLeafId})? decompress({
    required List<ChatMessage> all,
    required String summaryId,
    required String? activeLeafId,
  }) {
    final summary = byId(all, summaryId);
    if (summary == null || !summary.isSummary) return null;
    if (summary.coversMessageIds.isEmpty) return null;

    final lastCoveredId = summary.coversMessageIds.last;
    if (byId(all, lastCoveredId) == null) return null;

    final messages = <ChatMessage>[];
    for (final message in all) {
      if (message.id == summaryId) continue;
      if (message.parentId == summaryId) {
        messages.add(message.copyWith(parentId: lastCoveredId));
      } else {
        messages.add(message);
      }
    }

    final newLeaf = activeLeafId == summaryId ? lastCoveredId : activeLeafId;
    return (messages: messages, activeLeafId: newLeaf);
  }

  /// Resolve covered originals in path order (skip missing ids).
  static List<ChatMessage> coveredMessages(
    List<ChatMessage> all,
    ChatMessage summary,
  ) {
    if (!summary.isSummary) return const [];
    final byIdMap = {for (final m in all) m.id: m};
    return [
      for (final id in summary.coversMessageIds)
        if (byIdMap[id] != null) byIdMap[id]!,
    ];
  }

  /// Rough char-based token estimate for UI copy (≈ chars/4).
  static int estimateTokens(Iterable<ChatMessage> messages) {
    var chars = 0;
    for (final message in messages) {
      chars += message.content.length;
      chars += message.reasoningContent?.length ?? 0;
      for (final file in message.attachments) {
        chars += file.name.length + 32;
      }
    }
    return (chars / 4).ceil().clamp(0, 1 << 30);
  }
}
