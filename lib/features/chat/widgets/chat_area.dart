import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../providers/chat_provider.dart';
import '../screens/settings_screen.dart';
import 'chat_empty_state.dart';
import 'chat_input_bar.dart';
import 'message_list.dart';

/// Right-hand chat pane: AppBar + content + floating composer.
class ChatArea extends ConsumerWidget {
  const ChatArea({
    super.key,
    this.showMenuButton = false,
    this.showSettingsButton = true,
    this.menuTooltip = '历史会话',
    this.onMenuPressed,
  });

  final bool showMenuButton;
  final bool showSettingsButton;
  final String menuTooltip;
  final VoidCallback? onMenuPressed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(chatProvider.select((s) => s.activeSession));
    final isGenerating = ref.watch(chatProvider.select((s) => s.isGenerating));
    final rawTitle = session?.title ?? AppConstants.appName;
    final title = _shortTitle(rawTitle);
    final isEmpty = session == null || session.isEmpty;

    void dismissKeyboard() {
      FocusManager.instance.primaryFocus?.unfocus();
    }

    return ColoredBox(
      color: AppColors.background,
      child: Column(
        children: [
          AppBar(
            automaticallyImplyLeading: false,
            leading: showMenuButton
                ? IconButton(
                    tooltip: menuTooltip,
                    onPressed: () {
                      dismissKeyboard();
                      onMenuPressed?.call();
                    },
                    icon: const Icon(Icons.menu),
                  )
                : null,
            title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
            actions: [
              if (!isEmpty && !isGenerating)
                IconButton(
                  tooltip: 'Fork 当前对话',
                  onPressed: () {
                    dismissKeyboard();
                    final id = ref.read(chatProvider.notifier).forkSession();
                    if (id == null) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('已创建分支对话'),
                        duration: Duration(seconds: 2),
                      ),
                    );
                  },
                  icon: const Icon(Icons.call_split_rounded),
                ),
              if (showSettingsButton)
                IconButton(
                  tooltip: '设置',
                  onPressed: () {
                    dismissKeyboard();
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const SettingsScreen(),
                      ),
                    );
                  },
                  icon: const Icon(Icons.settings_outlined),
                ),
            ],
          ),
          Expanded(
            // Only empty state uses tap-to-dismiss; MessageList needs
            // SelectionArea drag / Cmd+C without a competing GestureDetector.
            child: isEmpty
                ? GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: dismissKeyboard,
                    child: const ChatEmptyState(),
                  )
                : const MessageList(),
          ),
          if (isGenerating)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: TextButton.icon(
                onPressed: () =>
                    ref.read(chatProvider.notifier).stopGeneration(),
                icon: const Icon(Icons.stop_circle_outlined, size: 18),
                label: const Text('停止生成'),
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.textSecondary,
                ),
              ),
            ),
          const ChatInputBar(),
        ],
      ),
    );
  }
}

/// Prefer a short session label; fall back to truncated first line.
String _shortTitle(String title) {
  final trimmed = title.trim();
  if (trimmed.isEmpty) return AppConstants.appName;
  if (trimmed == '新对话') return trimmed;

  final firstLine = trimmed.split(RegExp(r'[\r\n]+')).first.trim();
  if (firstLine.length <= 24) return firstLine;
  return '${firstLine.substring(0, 24)}…';
}
