import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_constants.dart';
import '../models/chat_message.dart';
import '../providers/chat_provider.dart';
import 'message_bubble.dart';

/// Chat transcript with auto-scroll while streaming / on new messages.
class MessageList extends ConsumerStatefulWidget {
  const MessageList({super.key});

  @override
  ConsumerState<MessageList> createState() => _MessageListState();
}

class _MessageListState extends ConsumerState<MessageList> {
  final ScrollController _controller = ScrollController();
  String? _lastFingerprint;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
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

  @override
  Widget build(BuildContext context) {
    final messages = ref.watch(
      chatProvider.select((s) => s.activeSession?.messages ?? const []),
    );
    final isGenerating = ref.watch(chatProvider.select((s) => s.isGenerating));

    final fingerprint = messages
        .map((m) => '${m.id}:${m.content.length}:${m.status.name}')
        .join('|');

    if (fingerprint != _lastFingerprint) {
      _lastFingerprint = fingerprint;
      _scrollToBottom(animated: isGenerating || messages.length > 1);
    }

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: AppConstants.chatContentMaxWidth,
        ),
        child: ListView.builder(
          controller: _controller,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
          itemCount: messages.length,
          itemBuilder: (context, index) {
            final ChatMessage message = messages[index];
            final isLastAssistant =
                !message.isUser &&
                index == messages.lastIndexWhere((m) => !m.isUser);
            return MessageBubble(
              key: ValueKey(message.id),
              message: message,
              showRegenerate: isLastAssistant && !isGenerating,
            );
          },
        ),
      ),
    );
  }
}
