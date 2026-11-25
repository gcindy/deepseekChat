import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../models/chat_message.dart';
import '../providers/chat_provider.dart';

/// Floating table-of-contents for user turns in the active chat.
///
/// Mirrors DeepSeek web: click a snippet to jump to that message.
class MessageOutline extends ConsumerWidget {
  const MessageOutline({super.key});

  static const double _panelWidth = 168;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final messages = ref.watch(
      chatProvider.select(
        (s) => s.activeSession?.visibleMessages ?? const [],
      ),
    );
    final userTurns = messages.where((m) => m.isUser).toList();
    if (userTurns.length < 2) return const SizedBox.shrink();

    return Material(
      elevation: 2,
      shadowColor: Colors.black26,
      color: AppColors.of(context).surface.withValues(alpha: 0.94),
      borderRadius: BorderRadius.circular(12),
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: _panelWidth,
          maxHeight: 280,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: ListView.separated(
            shrinkWrap: true,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            itemCount: userTurns.length,
            separatorBuilder: (_, _) => const SizedBox(height: 2),
            itemBuilder: (context, index) {
              final message = userTurns[index];
              return _OutlineTile(
                label: _snippet(message),
                excluded: message.excludedFromContext,
                onTap: () {
                  ref.read(chatProvider.notifier).jumpToMessage(message.id);
                },
              );
            },
          ),
        ),
      ),
    );
  }

  static String _snippet(ChatMessage message) {
    var text = message.content.trim();
    if (text.isEmpty && message.hasAttachments) {
      return message.attachments.first.name;
    }
    text = text.replaceAll(RegExp(r'\s+'), ' ');
    if (text.length <= 18) return text;
    return '${text.substring(0, 18)}…';
  }
}

class _OutlineTile extends StatefulWidget {
  const _OutlineTile({
    required this.label,
    required this.onTap,
    this.excluded = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool excluded;

  @override
  State<_OutlineTile> createState() => _OutlineTileState();
}

class _OutlineTileState extends State<_OutlineTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Material(
        color: _hovered ? AppColors.of(context).hover : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          onTap: widget.onTap,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Text(
              widget.excluded ? '⊘ ${widget.label}' : widget.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.25,
                color: widget.excluded
                    ? AppColors.of(context).textSecondary
                    : (_hovered
                        ? AppColors.primary
                        : AppColors.of(context).textSecondary),
                decoration: widget.excluded
                    ? TextDecoration.lineThrough
                    : TextDecoration.none,
                fontWeight: _hovered ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
