import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/constants/api_constants.dart';
import '../../../core/network/dio_client.dart';
import '../../../core/storage/hive_storage.dart';
import '../../auth/providers/auth_provider.dart';
import '../models/chat_group.dart';
import '../models/chat_message.dart';
import '../models/chat_session.dart';
import '../models/chat_attachment.dart';
import '../models/message_tree.dart';
import '../models/token_usage.dart';
import '../models/web_search.dart';
import '../services/deepseek_api.dart';
import '../services/session_repository.dart';
import '../services/stream_resume.dart';
import 'attachment_provider.dart';
import 'balance_provider.dart';
import 'composer_provider.dart';
import 'settings_provider.dart';

const _uuid = Uuid();
const _maxStreamRetries = 2;

class ChatState {
  const ChatState({
    this.sessions = const [],
    this.groups = const [],
    this.activeSessionId,
    this.isGenerating = false,
    this.isResuming = false,
    this.isCompressing = false,
    this.jumpToMessageId,
  });

  final List<ChatSession> sessions;
  final List<ChatGroup> groups;
  final String? activeSessionId;
  final bool isGenerating;

  /// True while recovering an interrupted stream (UI hint).
  final bool isResuming;

  /// True while an LLM summary compression request is in flight.
  final bool isCompressing;

  /// One-shot scroll target for the message outline navigator.
  final String? jumpToMessageId;

  ChatSession? get activeSession {
    if (activeSessionId == null) return null;
    for (final session in sessions) {
      if (session.id == activeSessionId) return session;
    }
    return null;
  }

  List<ChatSession> sessionsInGroup(String groupId) {
    return sessions.where((s) => s.groupId == groupId).toList();
  }

  List<ChatSession> get ungroupedSessions {
    return sessions.where((s) => s.groupId == null).toList();
  }

  ChatState copyWith({
    List<ChatSession>? sessions,
    List<ChatGroup>? groups,
    String? activeSessionId,
    bool? isGenerating,
    bool? isResuming,
    bool? isCompressing,
    String? jumpToMessageId,
    bool clearActive = false,
    bool clearJumpToMessage = false,
  }) {
    return ChatState(
      sessions: sessions ?? this.sessions,
      groups: groups ?? this.groups,
      activeSessionId: clearActive
          ? null
          : (activeSessionId ?? this.activeSessionId),
      isGenerating: isGenerating ?? this.isGenerating,
      isResuming: isResuming ?? this.isResuming,
      isCompressing: isCompressing ?? this.isCompressing,
      jumpToMessageId: clearJumpToMessage
          ? null
          : (jumpToMessageId ?? this.jumpToMessageId),
    );
  }
}

class ChatNotifier extends Notifier<ChatState> {
  CancelToken? _cancelToken;
  bool _deepThinkForCurrent = false;
  bool _webSearchForCurrent = false;
  bool _readUrlForCurrent = false;
  bool _userStopped = false;
  bool _resumeScheduled = false;
  Timer? _persistTimer;

  @override
  ChatState build() {
    ref.onDispose(() {
      // Soft-cancel only: keep MessageStatus.streaming in Hive so relaunch
      // can resume via chat-prefix continuation.
      _cancelToken?.cancel('disposed');
      _persistTimer?.cancel();
    });

    final cached = SessionRepository.load();
    late final ChatState initial;
    if (cached.sessions.isNotEmpty) {
      initial = ChatState(
        sessions: _sortSessions(cached.sessions),
        groups: cached.groups,
        activeSessionId: cached.activeSessionId,
      );
    } else {
      final now = DateTime.now();
      final session = ChatSession(
        id: _uuid.v4(),
        title: '新对话',
        createdAt: now,
        updatedAt: now,
      );
      initial = ChatState(
        sessions: [session],
        groups: cached.groups,
        activeSessionId: session.id,
      );
      // Persist the first empty session so relaunch keeps the same id.
      unawaited(
        SessionRepository.save(
          sessions: initial.sessions,
          groups: initial.groups,
          activeSessionId: initial.activeSessionId,
        ),
      );
    }

    // After the first frame, pick up any interrupted stream.
    if (!_resumeScheduled) {
      _resumeScheduled = true;
      Future.microtask(_tryResumeActiveStream);
    }
    return initial;
  }

  void selectSession(String id) {
    if (state.isGenerating) {
      _parkGeneration();
    }
    state = state.copyWith(activeSessionId: id);
    _persist(immediate: true);
    unawaited(_tryResumeActiveStream());
  }

  void createSession({String? groupId}) {
    if (state.isGenerating) {
      _parkGeneration();
    }
    final now = DateTime.now();
    final resolvedGroupId =
        groupId != null && state.groups.any((g) => g.id == groupId)
        ? groupId
        : null;
    final session = ChatSession(
      id: _uuid.v4(),
      title: '新对话',
      createdAt: now,
      updatedAt: now,
      groupId: resolvedGroupId,
    );
    state = state.copyWith(
      sessions: _sortSessions([session, ...state.sessions]),
      activeSessionId: session.id,
    );
    _persist(immediate: true);
  }

  void deleteSession(String id) {
    if (state.activeSessionId == id && state.isGenerating) {
      _parkGeneration();
    }
    final remaining = state.sessions
        .where((session) => session.id != id)
        .toList();
    final nextActive = state.activeSessionId == id
        ? (remaining.isEmpty ? null : remaining.first.id)
        : state.activeSessionId;

    state = ChatState(
      sessions: remaining,
      groups: state.groups,
      activeSessionId: nextActive,
      isGenerating: state.activeSessionId == id ? false : state.isGenerating,
      isResuming: state.activeSessionId == id ? false : state.isResuming,
    );
    _persist(immediate: true);
  }

  void renameSession(String id, String rawTitle) {
    final title = rawTitle.trim();
    if (title.isEmpty) return;
    final sessions = state.sessions.map((session) {
      if (session.id != id) return session;
      return session.copyWith(
        title: title,
        titleLocked: true,
        updatedAt: DateTime.now(),
      );
    }).toList();
    state = state.copyWith(sessions: _sortSessions(sessions));
    _persist(immediate: true);
  }

  void togglePinSession(String id) {
    final sessions = state.sessions.map((session) {
      if (session.id != id) return session;
      return session.copyWith(
        pinned: !session.pinned,
        updatedAt: DateTime.now(),
      );
    }).toList();
    state = state.copyWith(sessions: _sortSessions(sessions));
    _persist(immediate: true);
  }

  /// Create a conversation folder. Returns the new group id, or null if name empty.
  String? createGroup(String rawName) {
    final name = rawName.trim();
    if (name.isEmpty) return null;
    final now = DateTime.now();
    final group = ChatGroup(
      id: _uuid.v4(),
      name: name,
      createdAt: now,
      sortOrder: state.groups.length,
    );
    state = state.copyWith(groups: [...state.groups, group]);
    _persist(immediate: true);
    return group.id;
  }

  void renameGroup(String id, String rawName) {
    final name = rawName.trim();
    if (name.isEmpty) return;
    final groups = state.groups.map((group) {
      if (group.id != id) return group;
      return group.copyWith(name: name);
    }).toList();
    state = state.copyWith(groups: groups);
    _persist(immediate: true);
  }

  void toggleGroupExpanded(String id) {
    final groups = state.groups.map((group) {
      if (group.id != id) return group;
      return group.copyWith(expanded: !group.expanded);
    }).toList();
    state = state.copyWith(groups: groups);
    _persist(immediate: true);
  }

  /// Delete folder; sessions inside become ungrouped (not deleted).
  void deleteGroup(String id) {
    final groups = state.groups.where((g) => g.id != id).toList();
    final sessions = state.sessions.map((session) {
      if (session.groupId != id) return session;
      return session.copyWith(clearGroup: true);
    }).toList();
    state = state.copyWith(
      groups: groups,
      sessions: _sortSessions(sessions),
    );
    _persist(immediate: true);
  }

  void moveSessionToGroup(String sessionId, String? groupId) {
    if (groupId != null && !state.groups.any((g) => g.id == groupId)) return;
    final sessions = state.sessions.map((session) {
      if (session.id != sessionId) return session;
      if (groupId == null) {
        return session.copyWith(clearGroup: true, updatedAt: DateTime.now());
      }
      return session.copyWith(groupId: groupId, updatedAt: DateTime.now());
    }).toList();
    state = state.copyWith(sessions: _sortSessions(sessions));
    _persist(immediate: true);
  }

  /// Drag-reorder custom folders.
  ///
  /// [oldIndex]/[newIndex] match [SliverReorderableList.onReorderItem]
  /// (already adjusted when moving downward).
  void reorderGroups(int oldIndex, int newIndex) {
    if (oldIndex == newIndex) return;
    final groups = [...state.groups];
    if (oldIndex < 0 || oldIndex >= groups.length) return;
    if (newIndex < 0 || newIndex >= groups.length) return;
    final moved = groups.removeAt(oldIndex);
    groups.insert(newIndex, moved);
    final reindexed = [
      for (var i = 0; i < groups.length; i++)
        groups[i].copyWith(sortOrder: i),
    ];
    state = state.copyWith(groups: reindexed);
    _persist(immediate: true);
  }

  /// Request scroll-to a message inside the active transcript (consumed by UI).
  void jumpToMessage(String messageId) {
    state = state.copyWith(jumpToMessageId: messageId);
  }

  void clearJumpToMessage() {
    if (state.jumpToMessageId == null) return;
    state = state.copyWith(clearJumpToMessage: true);
  }

  /// Switch session / branch so [messageId] is on the visible path, then scroll.
  void revealAndJumpToMessage({
    required String sessionId,
    required String messageId,
  }) {
    if (state.isGenerating && state.activeSessionId != sessionId) {
      _parkGeneration();
    }

    final sessionIndex = state.sessions.indexWhere((s) => s.id == sessionId);
    if (sessionIndex < 0) return;
    final session = state.sessions[sessionIndex];
    final message = MessageTree.byId(session.messages, messageId);
    if (message == null) return;

    final leaf = MessageTree.deepestLeafId(session.messages, messageId);
    final needsSessionSwitch = state.activeSessionId != sessionId;
    final needsLeafSwitch = session.activeLeafId != leaf;

    if (needsSessionSwitch || needsLeafSwitch) {
      // Reveal-only: do not bump updatedAt (avoids reshuffling the sidebar).
      final updated = session.copyWith(activeLeafId: leaf);
      final sessions = [...state.sessions];
      sessions[sessionIndex] = updated;
      state = state.copyWith(
        sessions: sessions,
        activeSessionId: sessionId,
        jumpToMessageId: messageId,
      );
      _persist(immediate: needsSessionSwitch || needsLeafSwitch);
      if (needsSessionSwitch) {
        unawaited(_tryResumeActiveStream());
      }
      return;
    }

    jumpToMessage(messageId);
  }

  static List<ChatSession> _sortSessions(List<ChatSession> sessions) {
    final sorted = [...sessions];
    sorted.sort((a, b) {
      if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
      return b.updatedAt.compareTo(a.updatedAt);
    });
    return sorted;
  }

  Future<void> sendMessage(String rawText) async {
    final text = rawText.trim();
    final attachmentState = ref.read(attachmentProvider);
    final List<ChatAttachment> pendingAttachments = attachmentState.items;

    if (state.isGenerating || state.isCompressing) return;
    if (text.isEmpty && pendingAttachments.isEmpty) return;
    if (pendingAttachments.isNotEmpty &&
        (!attachmentState.allReady || attachmentState.anyFailed)) {
      return;
    }

    var session = state.activeSession;
    if (session == null) {
      createSession();
      session = state.activeSession!;
    }

    final composer = ref.read(composerProvider);
    _deepThinkForCurrent = composer.deepThinkEnabled;
    _webSearchForCurrent = composer.webSearchEnabled;
    _readUrlForCurrent = composer.readUrlEnabled;

    final attachments = ref
        .read(attachmentProvider.notifier)
        .takeReadyAttachments();

    final now = DateTime.now();
    final displayText = text.isNotEmpty
        ? text
        : (attachments.isEmpty ? '' : '请查看附件并回答。');
    final leafId = MessageTree.resolveLeafId(
      session.messages,
      session.activeLeafId,
    );
    final userId = _uuid.v4();
    final userMessage = ChatMessage(
      id: userId,
      parentId: leafId,
      role: ChatRole.user,
      content: displayText,
      createdAt: now,
      status: MessageStatus.completed,
      attachments: attachments,
    );
    final assistantId = _uuid.v4();
    final assistantMessage = ChatMessage(
      id: assistantId,
      parentId: userId,
      role: ChatRole.assistant,
      content: '',
      createdAt: now,
      status: MessageStatus.streaming,
      deepThink: _deepThinkForCurrent,
      webSearch: _webSearchForCurrent,
      readUrl: _readUrlForCurrent,
    );

    // Provisional title from the first user turn; model title may replace it.
    final requestAutoTitle = !session.titleLocked;
    final title = requestAutoTitle
        ? _provisionalTitle(text, attachments)
        : session.title;

    final history = [
      ...session.visibleMessages,
      userMessage,
    ];

    _replaceSession(
      session.copyWith(
        title: title,
        updatedAt: now,
        messages: [...session.messages, userMessage, assistantMessage],
        activeLeafId: assistantId,
      ),
      isGenerating: true,
      persistImmediate: true,
    );

    await _streamAssistant(
      sessionId: session.id,
      assistantId: assistantId,
      history: history,
      deepThink: _deepThinkForCurrent,
      webSearch: _webSearchForCurrent,
      readUrl: _readUrlForCurrent,
      enableTitle: requestAutoTitle,
    );
  }

  /// Regenerate the assistant reply under the same user turn (new sibling branch).
  Future<void> retryLast() async {
    if (state.isGenerating) return;
    final session = state.activeSession;
    if (session == null || session.messages.isEmpty) return;

    final path = session.visibleMessages;
    if (path.isEmpty) return;

    ChatMessage? targetAssistant;
    for (var i = path.length - 1; i >= 0; i--) {
      if (path[i].isAssistant) {
        targetAssistant = path[i];
        break;
      }
    }
    if (targetAssistant == null) return;

    final parentUser = MessageTree.byId(
      session.messages,
      targetAssistant.parentId,
    );
    if (parentUser == null || !parentUser.isUser) return;

    await _regenerateAssistant(
      session: session,
      parentUser: parentUser,
      replaceFailed: targetAssistant.hasError ||
          targetAssistant.status == MessageStatus.cancelled ||
          targetAssistant.content.isEmpty,
      failedAssistantId: targetAssistant.id,
    );
  }

  /// Regenerate a specific assistant message (creates a sibling branch).
  Future<void> regenerateAssistant(String assistantId) async {
    if (state.isGenerating) return;
    final session = state.activeSession;
    if (session == null) return;

    final assistant = MessageTree.byId(session.messages, assistantId);
    if (assistant == null || !assistant.isAssistant) return;
    final parentUser = MessageTree.byId(session.messages, assistant.parentId);
    if (parentUser == null || !parentUser.isUser) return;

    await _regenerateAssistant(
      session: session,
      parentUser: parentUser,
      replaceFailed: assistant.hasError ||
          assistant.status == MessageStatus.cancelled ||
          assistant.content.isEmpty,
      failedAssistantId: assistant.id,
    );
  }

  Future<void> _regenerateAssistant({
    required ChatSession session,
    required ChatMessage parentUser,
    required bool replaceFailed,
    required String failedAssistantId,
  }) async {
    final composer = ref.read(composerProvider);
    _deepThinkForCurrent = composer.deepThinkEnabled;
    _webSearchForCurrent = composer.webSearchEnabled;
    _readUrlForCurrent = composer.readUrlEnabled;

    final assistantId = _uuid.v4();
    final assistantMessage = ChatMessage(
      id: assistantId,
      parentId: parentUser.id,
      role: ChatRole.assistant,
      content: '',
      createdAt: DateTime.now(),
      status: MessageStatus.streaming,
      deepThink: _deepThinkForCurrent,
      webSearch: _webSearchForCurrent,
      readUrl: _readUrlForCurrent,
    );

    var allMessages = [...session.messages];
    if (replaceFailed) {
      // Keep the tree clean: drop empty/failed sibling instead of stacking junk.
      allMessages = allMessages
          .where((m) => m.id != failedAssistantId)
          .toList();
    }
    allMessages = [...allMessages, assistantMessage];

    final history = MessageTree.pathToLeaf(allMessages, parentUser.id);

    _replaceSession(
      session.copyWith(
        updatedAt: DateTime.now(),
        messages: allMessages,
        activeLeafId: assistantId,
      ),
      isGenerating: true,
      persistImmediate: true,
    );

    await _streamAssistant(
      sessionId: session.id,
      assistantId: assistantId,
      history: history,
      deepThink: _deepThinkForCurrent,
      webSearch: _webSearchForCurrent,
      readUrl: _readUrlForCurrent,
      enableTitle: !session.titleLocked,
    );
  }

  /// Edit a user turn → new sibling branch + fresh assistant reply.
  Future<void> editUserMessage(String messageId, String rawText) async {
    final text = rawText.trim();
    if (text.isEmpty || state.isGenerating) return;

    final session = state.activeSession;
    if (session == null) return;

    final original = MessageTree.byId(session.messages, messageId);
    if (original == null || !original.isUser) return;

    final composer = ref.read(composerProvider);
    _deepThinkForCurrent = composer.deepThinkEnabled;
    _webSearchForCurrent = composer.webSearchEnabled;
    _readUrlForCurrent = composer.readUrlEnabled;

    final now = DateTime.now();
    final userId = _uuid.v4();
    final userMessage = ChatMessage(
      id: userId,
      parentId: original.parentId,
      role: ChatRole.user,
      content: text,
      createdAt: now,
      status: MessageStatus.completed,
      attachments: original.attachments,
    );
    final assistantId = _uuid.v4();
    final assistantMessage = ChatMessage(
      id: assistantId,
      parentId: userId,
      role: ChatRole.assistant,
      content: '',
      createdAt: now,
      status: MessageStatus.streaming,
      deepThink: _deepThinkForCurrent,
      webSearch: _webSearchForCurrent,
      readUrl: _readUrlForCurrent,
    );

    final allMessages = [...session.messages, userMessage, assistantMessage];
    final history = MessageTree.pathToLeaf(allMessages, userId);

    _replaceSession(
      session.copyWith(
        updatedAt: now,
        messages: allMessages,
        activeLeafId: assistantId,
      ),
      isGenerating: true,
      persistImmediate: true,
    );

    await _streamAssistant(
      sessionId: session.id,
      assistantId: assistantId,
      history: history,
      deepThink: _deepThinkForCurrent,
      webSearch: _webSearchForCurrent,
      readUrl: _readUrlForCurrent,
      enableTitle: !session.titleLocked,
    );
  }

  /// Switch to a sibling branch at [messageId] (`delta` = -1 / +1).
  void switchBranch(String messageId, int delta) {
    if (state.isGenerating) return;
    final session = state.activeSession;
    if (session == null) return;

    final newLeaf = MessageTree.switchSiblingLeaf(
      all: session.messages,
      messageId: messageId,
      delta: delta,
    );
    if (newLeaf == null || newLeaf == session.activeLeafId) return;

    _replaceSession(
      session.copyWith(
        activeLeafId: newLeaf,
        updatedAt: DateTime.now(),
      ),
      persistImmediate: true,
    );
  }

  /// Keep [messageId] visible but omit it from the next API payload.
  void setMessageExcluded(String messageId, {required bool excluded}) {
    final session = state.activeSession;
    if (session == null) return;
    final index = session.messages.indexWhere((m) => m.id == messageId);
    if (index < 0) return;
    final message = session.messages[index];
    if (message.isStreaming) return;
    if (message.excludedFromContext == excluded) return;

    final messages = [...session.messages];
    messages[index] = message.copyWith(excludedFromContext: excluded);
    _replaceSession(
      session.copyWith(
        messages: messages,
        updatedAt: DateTime.now(),
      ),
      persistImmediate: true,
    );
  }

  void toggleMessageExcluded(String messageId) {
    final session = state.activeSession;
    if (session == null) return;
    final message = MessageTree.byId(session.messages, messageId);
    if (message == null) return;
    setMessageExcluded(
      messageId,
      excluded: !message.excludedFromContext,
    );
  }

  /// Hard-delete [messageId] and all descendants; re-anchor the active leaf.
  void deleteMessage(String messageId) {
    if (state.isGenerating || state.isCompressing) return;
    final session = state.activeSession;
    if (session == null) return;
    final target = MessageTree.byId(session.messages, messageId);
    if (target == null || target.isStreaming) return;
    if (target.isSummary) return;

    final result = MessageTree.deleteSubtree(
      all: session.messages,
      messageId: messageId,
      activeLeafId: session.activeLeafId,
    );

    _replaceSession(
      session.copyWith(
        messages: result.messages,
        activeLeafId: result.activeLeafId,
        clearActiveLeaf: result.activeLeafId == null,
        updatedAt: DateTime.now(),
      ),
      persistImmediate: true,
    );
  }


  bool canCompressUpTo(String messageId) {
    final session = state.activeSession;
    if (session == null) return false;
    if (state.isGenerating || state.isCompressing) return false;
    return MessageTree.canCompressUpTo(
      all: session.messages,
      activeLeafId: session.activeLeafId,
      endMessageId: messageId,
    );
  }

  Future<String?> compressUpTo(String messageId) async {
    if (state.isGenerating || state.isCompressing) return null;
    final session = state.activeSession;
    if (session == null) return null;

    final covered = MessageTree.compressibleRange(
      all: session.messages,
      activeLeafId: session.activeLeafId,
      endMessageId: messageId,
    );
    if (covered.length < 2) return '至少需要 2 条消息才能压缩';

    final apiKey = ref.read(settingsProvider).resolvedApiKey;
    if (apiKey.trim().isEmpty) return '请先配置 DeepSeek API Key';

    final beforeTokens = MessageTree.estimateTokens(covered);
    state = state.copyWith(isCompressing: true);
    try {
      final summaryText =
          await ref.read(deepSeekApiProvider).summarizeTranscript(
                apiKey: apiKey,
                messages: covered,
              );

      final live = state.activeSession;
      if (live == null || live.id != session.id) {
        return '会话已切换，压缩已取消';
      }

      final result = MessageTree.compressUpTo(
        all: live.messages,
        activeLeafId: live.activeLeafId,
        endMessageId: messageId,
        summaryId: _uuid.v4(),
        summaryContent: summaryText,
      );
      if (result == null) return '无法压缩该段对话';

      final afterTokens = MessageTree.estimateTokens([result.summary]);
      _replaceSession(
        live.copyWith(
          messages: result.messages,
          activeLeafId: result.activeLeafId,
          updatedAt: DateTime.now(),
        ),
        persistImmediate: true,
      );
      return '已压缩 ${result.covered.length} 条 · 约 $beforeTokens→$afterTokens tokens';
    } on DeepSeekApiException catch (e) {
      return e.message;
    } catch (e) {
      return '压缩失败：$e';
    } finally {
      state = state.copyWith(isCompressing: false);
    }
  }

  void decompressSummary(String summaryId) {
    if (state.isGenerating || state.isCompressing) return;
    final session = state.activeSession;
    if (session == null) return;

    final result = MessageTree.decompress(
      all: session.messages,
      summaryId: summaryId,
      activeLeafId: session.activeLeafId,
    );
    if (result == null) return;

    _replaceSession(
      session.copyWith(
        messages: result.messages,
        activeLeafId: result.activeLeafId,
        updatedAt: DateTime.now(),
      ),
      persistImmediate: true,
    );
  }

  void setSummaryExpanded(String summaryId, {required bool expanded}) {
    final session = state.activeSession;
    if (session == null) return;
    final index = session.messages.indexWhere((m) => m.id == summaryId);
    if (index < 0) return;
    final message = session.messages[index];
    if (!message.isSummary || message.summaryExpanded == expanded) return;

    final messages = [...session.messages];
    messages[index] = message.copyWith(summaryExpanded: expanded);
    _replaceSession(
      session.copyWith(messages: messages, updatedAt: DateTime.now()),
      persistImmediate: true,
    );
  }

  void toggleSummaryExpanded(String summaryId) {
    final session = state.activeSession;
    if (session == null) return;
    final message = MessageTree.byId(session.messages, summaryId);
    if (message == null || !message.isSummary) return;
    setSummaryExpanded(summaryId, expanded: !message.summaryExpanded);
  }

  Future<String?> regenerateSummary(String summaryId) async {
    if (state.isGenerating || state.isCompressing) return null;
    final session = state.activeSession;
    if (session == null) return null;
    final summary = MessageTree.byId(session.messages, summaryId);
    if (summary == null || !summary.isSummary) return null;

    final covered = MessageTree.coveredMessages(session.messages, summary);
    if (covered.length < 2) return '原文不足，无法重新生成';

    final apiKey = ref.read(settingsProvider).resolvedApiKey;
    if (apiKey.trim().isEmpty) return '请先配置 DeepSeek API Key';

    state = state.copyWith(isCompressing: true);
    try {
      final summaryText =
          await ref.read(deepSeekApiProvider).summarizeTranscript(
                apiKey: apiKey,
                messages: covered,
              );
      final live = state.activeSession;
      if (live == null || live.id != session.id) {
        return '会话已切换，已取消';
      }
      final index = live.messages.indexWhere((m) => m.id == summaryId);
      if (index < 0) return '摘要节点已不存在';

      final messages = [...live.messages];
      messages[index] = messages[index].copyWith(content: summaryText);
      _replaceSession(
        live.copyWith(messages: messages, updatedAt: DateTime.now()),
        persistImmediate: true,
      );
      return '摘要已更新';
    } on DeepSeekApiException catch (e) {
      return e.message;
    } catch (e) {
      return '重新生成失败：$e';
    } finally {
      state = state.copyWith(isCompressing: false);
    }
  }

  /// Fork the current visible path into a new standalone session (ChatGPT-style).
  String? forkSession({String? fromMessageId}) {
    if (state.isGenerating) return null;
    final session = state.activeSession;
    if (session == null || session.messages.isEmpty) return null;

    var path = session.visibleMessages;
    if (path.isEmpty) return null;

    if (fromMessageId != null) {
      final index = path.indexWhere((m) => m.id == fromMessageId);
      if (index < 0) return null;
      path = path.sublist(0, index + 1);
    }

    final cloned = MessageTree.clonePathAsLinear(
      path,
      newId: _uuid.v4,
      all: session.messages,
    );
    final now = DateTime.now();
    final titleBase = session.title == '新对话'
        ? '分支对话'
        : '${session.title}（分支）';
    final title = titleBase.length > 28
        ? '${titleBase.substring(0, 28)}…'
        : titleBase;

    final forked = ChatSession(
      id: _uuid.v4(),
      title: title,
      createdAt: now,
      updatedAt: now,
      messages: cloned,
      activeLeafId: cloned.isEmpty ? null : cloned.last.id,
      groupId: session.groupId,
      titleLocked: true,
    );

    state = state.copyWith(
      sessions: _sortSessions([forked, ...state.sessions]),
      activeSessionId: forked.id,
    );
    _persist(immediate: true);
    return forked.id;
  }

  /// Explicit user stop — mark cancelled so we do not auto-resume.
  void stopGeneration() {
    _userStopped = true;
    _cancelToken?.cancel('user_stopped');
    _cancelToken = null;

    final session = state.activeSession;
    if (session == null) {
      state = state.copyWith(isGenerating: false, isResuming: false);
      return;
    }

    final messages = session.messages.map((m) {
      if (!m.isStreaming) return m;
      return m.copyWith(status: MessageStatus.cancelled);
    }).toList();

    _replaceSession(
      session.copyWith(messages: messages, updatedAt: DateTime.now()),
      isGenerating: false,
      persistImmediate: true,
    );
    state = state.copyWith(isResuming: false);
  }

  /// Soft interrupt (session switch / dispose): keep streaming checkpoint.
  void _parkGeneration() {
    _userStopped = false;
    _cancelToken?.cancel('parked');
    _cancelToken = null;
    state = state.copyWith(isGenerating: false, isResuming: false);
    _persist(immediate: true);
  }

  /// Resume the active session's interrupted assistant stream, if any.
  Future<void> _tryResumeActiveStream() async {
    if (state.isGenerating) return;
    final session = state.activeSession;
    if (session == null) return;

    final assistant =
        StreamResume.findResumableAssistant(session.visibleMessages);
    if (assistant == null) return;

    final parent = MessageTree.byId(session.messages, assistant.parentId);
    if (parent == null) return;

    final history = MessageTree.pathToLeaf(session.messages, parent.id);
    _deepThinkForCurrent = assistant.deepThink;
    _webSearchForCurrent = assistant.webSearch;
    _readUrlForCurrent = assistant.readUrl;

    state = state.copyWith(isGenerating: true, isResuming: true);
    await _streamAssistant(
      sessionId: session.id,
      assistantId: assistant.id,
      history: history,
      deepThink: assistant.deepThink,
      webSearch: assistant.webSearch,
      readUrl: assistant.readUrl,
      resume: true,
    );
  }

  Future<void> _streamAssistant({
    required String sessionId,
    required String assistantId,
    required List<ChatMessage> history,
    required bool deepThink,
    required bool webSearch,
    required bool readUrl,
    bool resume = false,
    bool enableTitle = false,
    int attempt = 0,
  }) async {
    final api = ref.read(deepSeekApiProvider);
    final apiKey = ref.read(settingsProvider).resolvedApiKey;
    _cancelToken = CancelToken();
    _userStopped = false;
    state = state.copyWith(isResuming: resume);

    // Seed from the persisted checkpoint when resuming.
    ChatMessage? checkpoint;
    for (final session in state.sessions) {
      if (session.id != sessionId) continue;
      checkpoint = MessageTree.byId(session.messages, assistantId);
      break;
    }

    final mode = resume && checkpoint != null
        ? StreamResume.modeFor(checkpoint)
        : StreamResumeMode.fresh;

    var content = '';
    var reasoning = '';
    var sources = <WebSource>[];
    var citations = <UrlCitation>[];
    List<Map<String, dynamic>>? serverToolCalls;
    SearchActivity? searchActivity;
    ChatMessage? prefixAssistant;

    switch (mode) {
      case StreamResumeMode.prefixContinue:
        content = checkpoint!.content;
        reasoning = checkpoint.reasoningContent ?? '';
        sources = [...checkpoint.sources];
        citations = [...checkpoint.citations];
        serverToolCalls = checkpoint.serverToolCalls;
        searchActivity = checkpoint.searchActivity;
        prefixAssistant = checkpoint;
      case StreamResumeMode.restartSameTurn:
        // Web-tool replies cannot be prefixed — clear and resend the turn.
        content = '';
        reasoning = '';
        sources = const [];
        citations = const [];
        serverToolCalls = null;
        searchActivity = null;
        _patchAssistant(
          sessionId: sessionId,
          assistantId: assistantId,
          content: '',
          reasoning: null,
          sources: const [],
          citations: const [],
          clearServerToolCalls: true,
          clearSearchActivity: true,
          clearReasoning: true,
          status: MessageStatus.streaming,
          persistImmediate: true,
        );
      case StreamResumeMode.fresh:
        if (resume && checkpoint != null) {
          content = checkpoint.content;
          reasoning = checkpoint.reasoningContent ?? '';
          sources = [...checkpoint.sources];
          citations = [...checkpoint.citations];
          serverToolCalls = checkpoint.serverToolCalls;
          searchActivity = checkpoint.searchActivity;
        }
    }

    String? finishReason;
    String? generatedTitle;
    String? filterMessage;
    TokenUsage? usage;

    try {
      final settings = ref.read(settingsProvider);
      final boundUser = ref.read(authProvider);
      final deviceId =
          HiveStorage.settings.get(ApiConstants.hiveDeviceId) as String?;
      final userId = (boundUser?.id.isNotEmpty ?? false)
          ? boundUser!.id
          : deviceId;

      final stream = api.streamChat(
        apiKey: apiKey,
        messages: history,
        deepThink: deepThink,
        webSearch: webSearch,
        readUrl: readUrl,
        enableTitle: enableTitle && !resume,
        safetyCheck: settings.safetyCheckEnabled,
        injectUserMetadata: settings.userMetadataEnabled,
        userLocation: settings.userLocation,
        locale: PlatformDispatcher.instance.locale,
        userId: userId,
        prefixAssistant: prefixAssistant,
        cancelToken: _cancelToken,
      );

      await for (final chunk in stream) {
        if (state.activeSessionId != sessionId) break;

        if (chunk.contentDelta != null) {
          content += chunk.contentDelta!;
        }
        if (chunk.reasoningDelta != null) {
          reasoning += chunk.reasoningDelta!;
        }
        if (chunk.searchActivity != null) {
          searchActivity = chunk.searchActivity;
        }
        if (chunk.sources != null && chunk.sources!.isNotEmpty) {
          final seen = {for (final s in sources) s.url};
          for (final s in chunk.sources!) {
            if (s.url.isEmpty || !seen.add(s.url)) continue;
            sources.add(s);
          }
        }
        if (chunk.citations != null) {
          citations = chunk.citations!;
        }
        if (chunk.serverToolCalls != null) {
          serverToolCalls = chunk.serverToolCalls;
          final fromCalls = sourcesFromServerToolCalls(serverToolCalls);
          if (fromCalls.isNotEmpty) {
            sources = fromCalls;
          }
        }
        if (chunk.title != null && chunk.title!.trim().isNotEmpty) {
          generatedTitle = chunk.title!.trim();
        }
        if (chunk.usage != null) {
          usage = chunk.usage;
        }
        if (chunk.finishReason != null) {
          finishReason = chunk.finishReason;
          if (finishReason == 'content_filter') {
            filterMessage = chunk.rawError ?? '内容未通过安全审核';
          }
        }

        _patchAssistant(
          sessionId: sessionId,
          assistantId: assistantId,
          content: content,
          reasoning: reasoning.isEmpty ? null : reasoning,
          sources: sources,
          citations: citations,
          serverToolCalls: serverToolCalls,
          searchActivity: searchActivity,
          usage: usage,
          status: MessageStatus.streaming,
        );
      }

      if (finishReason == 'length' &&
          attempt < _maxStreamRetries &&
          !_userStopped &&
          state.activeSessionId == sessionId &&
          (content.isNotEmpty || reasoning.isNotEmpty) &&
          !webSearch &&
          !readUrl) {
        await _streamAssistant(
          sessionId: sessionId,
          assistantId: assistantId,
          history: history,
          deepThink: deepThink,
          webSearch: webSearch,
          readUrl: readUrl,
          resume: true,
          enableTitle: enableTitle,
          attempt: attempt + 1,
        );
        return;
      }

      if (finishReason == 'content_filter' &&
          state.activeSessionId == sessionId &&
          !_userStopped) {
        _failAssistant(
          sessionId: sessionId,
          assistantId: assistantId,
          content: '',
          reasoning: '',
          sources: sources,
          citations: citations,
          serverToolCalls: serverToolCalls,
          searchActivity: searchActivity,
          usage: usage,
          message: filterMessage ?? '内容未通过安全审核',
        );
        return;
      }

      if (state.activeSessionId == sessionId && !_userStopped) {
        _patchAssistant(
          sessionId: sessionId,
          assistantId: assistantId,
          content: content,
          reasoning: reasoning.isEmpty ? null : reasoning,
          sources: sources,
          citations: citations,
          serverToolCalls: serverToolCalls,
          searchActivity: searchActivity?.copyWith(inProgress: false),
          usage: usage,
          status: MessageStatus.completed,
          persistImmediate: true,
        );
        if (enableTitle) {
          _finalizeSessionTitle(sessionId, generatedTitle);
        }
        if (usage != null) {
          unawaited(ref.read(balanceProvider.notifier).refresh());
        }
      }
      state = state.copyWith(isGenerating: false, isResuming: false);
      _persist(immediate: true);
    } on DioException catch (e) {
      if (CancelToken.isCancel(e) || e.type == DioExceptionType.cancel) {
        // User stop already marked cancelled; park/dispose keeps streaming.
        state = state.copyWith(isGenerating: false, isResuming: false);
        _persist(immediate: true);
        return;
      }

      // Network blip — auto-resume from checkpoint a few times.
      if (attempt < _maxStreamRetries && !_userStopped) {
        _patchAssistant(
          sessionId: sessionId,
          assistantId: assistantId,
          content: content,
          reasoning: reasoning.isEmpty ? null : reasoning,
          sources: sources,
          citations: citations,
          serverToolCalls: serverToolCalls,
          searchActivity: searchActivity,
          status: MessageStatus.streaming,
          persistImmediate: true,
        );
        await Future<void>.delayed(Duration(milliseconds: 400 * (attempt + 1)));
        if (_userStopped || state.activeSessionId != sessionId) {
          state = state.copyWith(isGenerating: false, isResuming: false);
          _persist(immediate: true);
          return;
        }
        await _streamAssistant(
          sessionId: sessionId,
          assistantId: assistantId,
          history: history,
          deepThink: deepThink,
          webSearch: webSearch,
          readUrl: readUrl,
          resume: true,
          enableTitle: enableTitle,
          attempt: attempt + 1,
        );
        return;
      }

      _failAssistant(
        sessionId: sessionId,
        assistantId: assistantId,
        content: content,
        reasoning: reasoning,
        sources: sources,
        citations: citations,
        serverToolCalls: serverToolCalls,
        searchActivity: searchActivity,
        message: '网络连接失败，请检查网络后重试',
      );
    } on DeepSeekApiException catch (e) {
      _failAssistant(
        sessionId: sessionId,
        assistantId: assistantId,
        content: content,
        reasoning: reasoning,
        sources: sources,
        citations: citations,
        serverToolCalls: serverToolCalls,
        searchActivity: searchActivity,
        message: e.message,
      );
    } catch (e) {
      _failAssistant(
        sessionId: sessionId,
        assistantId: assistantId,
        content: content,
        reasoning: reasoning,
        sources: sources,
        citations: citations,
        serverToolCalls: serverToolCalls,
        searchActivity: searchActivity,
        message: '发生未知错误：$e',
      );
    } finally {
      _cancelToken = null;
      if (state.isGenerating || state.isResuming) {
        state = state.copyWith(isGenerating: false, isResuming: false);
        _persist(immediate: true);
      }
    }
  }

  void _failAssistant({
    required String sessionId,
    required String assistantId,
    required String content,
    required String reasoning,
    required String message,
    List<WebSource> sources = const [],
    List<UrlCitation> citations = const [],
    List<Map<String, dynamic>>? serverToolCalls,
    SearchActivity? searchActivity,
    TokenUsage? usage,
  }) {
    _patchAssistant(
      sessionId: sessionId,
      assistantId: assistantId,
      content: content,
      reasoning: reasoning.isEmpty ? null : reasoning,
      sources: sources,
      citations: citations,
      serverToolCalls: serverToolCalls,
      searchActivity: searchActivity?.copyWith(inProgress: false),
      usage: usage,
      status: MessageStatus.error,
      errorMessage: message,
      persistImmediate: true,
    );
    state = state.copyWith(isGenerating: false, isResuming: false);
  }

  void _patchAssistant({
    required String sessionId,
    required String assistantId,
    required String content,
    String? reasoning,
    required MessageStatus status,
    String? errorMessage,
    List<WebSource>? sources,
    List<UrlCitation>? citations,
    List<Map<String, dynamic>>? serverToolCalls,
    SearchActivity? searchActivity,
    TokenUsage? usage,
    bool clearServerToolCalls = false,
    bool clearSearchActivity = false,
    bool clearReasoning = false,
    bool persistImmediate = false,
  }) {
    final sessions = state.sessions.map((session) {
      if (session.id != sessionId) return session;
      final messages = session.messages.map((m) {
        if (m.id != assistantId) return m;
        return m.copyWith(
          content: content,
          reasoningContent: reasoning,
          sources: sources,
          citations: citations,
          serverToolCalls: serverToolCalls,
          searchActivity: searchActivity,
          usage: usage,
          status: status,
          errorMessage: errorMessage,
          clearError: errorMessage == null && status != MessageStatus.error,
          clearServerToolCalls: clearServerToolCalls,
          clearSearchActivity: clearSearchActivity,
          clearReasoning: clearReasoning,
        );
      }).toList();
      return session.copyWith(messages: messages, updatedAt: DateTime.now());
    }).toList();

    state = state.copyWith(sessions: sessions);
    _persist(immediate: persistImmediate);
  }

  void _replaceSession(
    ChatSession session, {
    bool? isGenerating,
    bool persistImmediate = false,
  }) {
    final sessions = state.sessions
        .map((s) => s.id == session.id ? session : s)
        .toList();
    state = state.copyWith(
      sessions: _sortSessions(sessions),
      isGenerating: isGenerating,
    );
    _persist(immediate: persistImmediate);
  }

  /// Fallback sidebar title from the first user turn (before model title).
  static String _provisionalTitle(
    String text,
    List<ChatAttachment> attachments,
  ) {
    final source = text.isNotEmpty
        ? text
        : (attachments.isNotEmpty ? attachments.first.name : '新对话');
    final singleLine = source.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (singleLine.isEmpty) return '新对话';
    return singleLine.length > 24
        ? '${singleLine.substring(0, 24)}…'
        : singleLine;
  }

  /// Apply model title when present, then lock so later turns skip `title.enabled`.
  void _finalizeSessionTitle(String sessionId, String? generatedTitle) {
    final cleaned = generatedTitle?.replaceAll(RegExp(r'\s+'), ' ').trim();
    final sessions = state.sessions.map((session) {
      if (session.id != sessionId) return session;
      if (session.titleLocked) return session;
      final nextTitle = (cleaned != null && cleaned.isNotEmpty)
          ? (cleaned.length > 40 ? '${cleaned.substring(0, 40)}…' : cleaned)
          : session.title;
      return session.copyWith(
        title: nextTitle,
        titleLocked: true,
        updatedAt: DateTime.now(),
      );
    }).toList();
    state = state.copyWith(sessions: _sortSessions(sessions));
  }

  void _persist({bool immediate = false}) {
    _persistTimer?.cancel();
    if (immediate) {
      unawaited(_persistNow());
      return;
    }
    _persistTimer = Timer(const Duration(milliseconds: 400), () {
      unawaited(_persistNow());
    });
  }

  Future<void> _persistNow() {
    return SessionRepository.save(
      sessions: state.sessions,
      groups: state.groups,
      activeSessionId: state.activeSessionId,
    );
  }
}

final chatProvider = NotifierProvider<ChatNotifier, ChatState>(
  ChatNotifier.new,
);
