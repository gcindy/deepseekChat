import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../../chat/models/chat_session.dart';
import '../../chat/providers/chat_provider.dart';
import '../../chat/screens/settings_screen.dart';

/// Conversation history panel used both as Drawer (mobile) and fixed rail (desktop).
class Sidebar extends ConsumerWidget {
  const Sidebar({
    super.key,
    this.isDrawer = false,
    this.collapsed = false,
    this.onToggleCollapse,
    this.onSessionSelected,
  });

  final bool isDrawer;
  final bool collapsed;
  final VoidCallback? onToggleCollapse;
  final VoidCallback? onSessionSelected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chatState = ref.watch(chatProvider);
    final sessions = chatState.sessions;
    final width = isDrawer
        ? null
        : (collapsed
            ? AppConstants.sidebarCollapsedWidth
            : AppConstants.sidebarWidth);

    return Material(
      color: AppColors.sidebarBg,
      child: SafeArea(
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeInOut,
          width: width,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(
                  collapsed ? 8 : 16,
                  12,
                  collapsed ? 8 : 12,
                  8,
                ),
                child: collapsed
                    ? Column(
                        children: [
                          const Icon(
                            Icons.waves,
                            color: AppColors.primary,
                            size: 22,
                          ),
                          const SizedBox(height: 4),
                          if (onToggleCollapse != null)
                            IconButton(
                              tooltip: '展开菜单',
                              onPressed: onToggleCollapse,
                              icon: const Icon(
                                Icons.keyboard_double_arrow_right,
                                size: 20,
                              ),
                            ),
                        ],
                      )
                    : Row(
                        children: [
                          const Icon(
                            Icons.waves,
                            color: AppColors.primary,
                            size: 22,
                          ),
                          const SizedBox(width: 8),
                          const Expanded(
                            child: Text(
                              AppConstants.appName,
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ),
                          if (isDrawer)
                            IconButton(
                              tooltip: '关闭',
                              onPressed: () =>
                                  Navigator.of(context).maybePop(),
                              icon: const Icon(Icons.close, size: 20),
                            )
                          else if (onToggleCollapse != null)
                            IconButton(
                              tooltip: '折叠菜单',
                              onPressed: onToggleCollapse,
                              icon: const Icon(
                                Icons.keyboard_double_arrow_left,
                                size: 20,
                              ),
                            ),
                        ],
                      ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(
                  collapsed ? 8 : 12,
                  4,
                  collapsed ? 8 : 12,
                  12,
                ),
                child: _NewChatButton(
                  collapsed: collapsed,
                  onPressed: () {
                    ref.read(chatProvider.notifier).createSession();
                    onSessionSelected?.call();
                  },
                ),
              ),
              if (!collapsed)
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Text(
                    '历史会话',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              Expanded(
                child: sessions.isEmpty
                    ? Center(
                        child: collapsed
                            ? const SizedBox.shrink()
                            : const Text(
                                '暂无会话',
                                style: TextStyle(
                                  color: AppColors.textSecondary,
                                ),
                              ),
                      )
                    : ListView.builder(
                        padding: EdgeInsets.fromLTRB(
                          collapsed ? 6 : 8,
                          0,
                          collapsed ? 6 : 8,
                          16,
                        ),
                        itemCount: sessions.length,
                        itemBuilder: (context, index) {
                          final session = sessions[index];
                          final selected =
                              session.id == chatState.activeSessionId;
                          return _SessionTile(
                            session: session,
                            selected: selected,
                            collapsed: collapsed,
                            onTap: () {
                              ref
                                  .read(chatProvider.notifier)
                                  .selectSession(session.id);
                              onSessionSelected?.call();
                            },
                            onDelete: () {
                              ref
                                  .read(chatProvider.notifier)
                                  .deleteSession(session.id);
                            },
                          );
                        },
                      ),
              ),
              const Divider(height: 1, color: AppColors.border),
              if (collapsed)
                IconButton(
                  tooltip: '设置',
                  onPressed: () => _openSettings(context),
                  icon: const Icon(Icons.settings_outlined, size: 20),
                )
              else
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.settings_outlined, size: 20),
                  title: const Text('设置', style: TextStyle(fontSize: 14)),
                  onTap: () => _openSettings(context),
                ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  void _openSettings(BuildContext context) {
    final navigator = Navigator.of(context);
    if (isDrawer) {
      navigator.pop();
    }
    navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => const SettingsScreen(),
      ),
    );
  }
}

class _NewChatButton extends StatelessWidget {
  const _NewChatButton({
    required this.onPressed,
    this.collapsed = false,
  });

  final VoidCallback onPressed;
  final bool collapsed;

  static String get _newChatLabel {
    switch (defaultTargetPlatform) {
      case TargetPlatform.macOS:
        return '开启新对话 (⌘N)';
      case TargetPlatform.windows:
      case TargetPlatform.linux:
        return '开启新对话 (Ctrl+N)';
      default:
        return '开启新对话';
    }
  }

  @override
  Widget build(BuildContext context) {
    final label = _newChatLabel;

    if (collapsed) {
      return Tooltip(
        message: label,
        child: Material(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            onTap: onPressed,
            borderRadius: BorderRadius.circular(12),
            child: Container(
              height: 42,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.border),
              ),
              child: const Icon(Icons.add, size: 18, color: AppColors.primary),
            ),
          ),
        ),
      );
    }

    return Tooltip(
      message: label,
      child: Material(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            height: 42,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.border),
            ),
            child: const Row(
              children: [
                Icon(Icons.add, size: 18, color: AppColors.primary),
                SizedBox(width: 8),
                Text(
                  '开启新对话',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SessionTile extends StatelessWidget {
  const _SessionTile({
    required this.session,
    required this.selected,
    required this.onTap,
    required this.onDelete,
    this.collapsed = false,
  });

  final ChatSession session;
  final bool selected;
  final bool collapsed;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    if (collapsed) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Tooltip(
          message: session.title,
          child: Material(
            color: selected ? AppColors.hover : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                height: 40,
                child: Icon(
                  Icons.chat_bubble_outline,
                  size: 16,
                  color: selected
                      ? AppColors.primary
                      : AppColors.textSecondary,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Material(
        color: selected ? AppColors.hover : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 4, 10),
            child: Row(
              children: [
                Icon(
                  Icons.chat_bubble_outline,
                  size: 16,
                  color: selected
                      ? AppColors.primary
                      : AppColors.textSecondary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    session.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight:
                          selected ? FontWeight.w600 : FontWeight.w400,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: '删除',
                  onPressed: onDelete,
                  icon: const Icon(
                    Icons.delete_outline,
                    size: 16,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
