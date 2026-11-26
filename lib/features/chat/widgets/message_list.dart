import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_constants.dart';
import '../models/chat_message.dart';
import '../models/message_tree.dart';
import '../providers/chat_provider.dart';
import '../providers/message_search_provider.dart';
import 'message_bubble.dart';
import 'message_outline.dart';

/// Chat transcript with auto-scroll while streaming / on new messages,
/// plus a floating outline to jump to earlier user turns.
class MessageList extends ConsumerStatefulWidget {
  const MessageList({super.key});

  @override
  ConsumerState<MessageList> createState() => _MessageListState();
}

class _MessageListState extends ConsumerState<MessageList> {
  final ScrollController _controller = ScrollController();
  final Map<String, GlobalKey> _messageKeys = {};
  String? _lastFingerprint;
  String? _pendingJumpId;
  int _jumpRetries = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  GlobalKey _keyFor(String messageId) {
    return _messageKeys.putIfAbsent(messageId, GlobalKey.new);
  }

  void _scrollToBottom({bool animated = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_controller.hasClients) return;
      final target = _controller.position.maxScrollExtent;
      if (animated) {
        _controller.animateTo(
          target,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
        );
      } else {
        _controller.jumpTo(target);
      }
    });
  }

  void _scrollToMessage(String messageId, List<ChatMessage> messages) {
    _pendingJumpId = messageId;
    _jumpRetries = 0;
    _attemptJump(messageId, messages);
  }

  void _attemptJump(String messageId, List<ChatMessage> messages) {
    if (!mounted || _pendingJumpId != messageId) return;

    final key = _messageKeys[messageId];
    final ctx = key?.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
        alignment: 0.08,
      );
      _pendingJumpId = null;
      ref.read(chatProvider.notifier).clearJumpToMessage();
      return;
    }

    final index = messages.indexWhere((m) => m.id == messageId);
    if (index < 0 || !_controller.hasClients) {
      _pendingJumpId = null;
      ref.read(chatProvider.notifier).clearJumpToMessage();
      return;
    }

    if (_jumpRetries >= 8) {
      _pendingJumpId = null;
      ref.read(chatProvider.notifier).clearJumpToMessage();
      return;
    }

    _jumpRetries++;
    final extent = _controller.position.maxScrollExtent;
    final estimated = messages.isEmpty
        ? 0.0
        : (index / messages.length) * extent;
    _controller.jumpTo(estimated.clamp(0.0, extent));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _attemptJump(messageId, messages);
    });
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(chatProvider.select((s) => s.activeSession));
    final allMessages = session?.messages ?? const <ChatMessage>[];
    final messages = session?.visibleMessages ?? const <ChatMessage>[];
    final isGenerating = ref.watch(chatProvider.select((s) => s.isGenerating));
    final hasSearchHighlight = ref.watch(
      messageSearchProvider.select((s) => s.hasHighlight),
    );

    ref.listen<String?>(
      chatProvider.select((s) => s.jumpToMessageId),
      (previous, next) {
        if (next == null || next == _pendingJumpId) return;
        _scrollToMessage(next, messages);
      },
    );

    final fingerprint =
        '${session?.activeLeafId}|${messages.map((m) => '${m.id}:${m.content.length}:${m.status.name}:${m.summaryExpanded}:${m.coversMessageIds.length}').join('|')}';

    if (fingerprint != _lastFingerprint) {
      _lastFingerprint = fingerprint;
      // Don't yank away from a search jump target.
      if (_pendingJumpId == null && !hasSearchHighlight) {
        _scrollToBottom(animated: isGenerating || messages.length > 1);
      }
    }

    final aliveIds = messages.map((m) => m.id).toSet();
    _messageKeys.removeWhere((id, _) => !aliveIds.contains(id));

    final showOutline = MediaQuery.sizeOf(context).width >= 560;

    return Stack(
      children: [
        Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: AppConstants.chatContentMaxWidth,
            ),
            // One SelectionArea so drag-select can span paragraphs / messages
            // (nested SelectableText would isolate each block).
            child: SelectionArea(
              child: ListView.builder(
                controller: _controller,
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                itemCount: messages.length,
                itemBuilder: (context, index) {
                  final ChatMessage message = messages[index];
                  final isLastAssistant =
                      !message.isUser &&
                      index == messages.lastIndexWhere((m) => !m.isUser);
                  final pos = MessageTree.siblingPosition(allMessages, message);
                  return KeyedSubtree(
                    key: _keyFor(message.id),
                    child: MessageBubble(
                      key: ValueKey(message.id),
                      message: message,
                      showRegenerate: isLastAssistant && !isGenerating,
                      branchIndex: pos.index,
                      branchTotal: pos.total,
                      canFork: !isGenerating && messages.isNotEmpty,
                    ),
                  );
                },
              ),
            ),
          ),
        ),
        if (showOutline)
          const Positioned(
            right: 12,
            top: 24,
            child: MessageOutline(),
          ),
      ],
    );
  }
}
