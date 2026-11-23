import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../../auth/widgets/account_pill.dart';
import '../../chat/models/chat_session.dart';
import '../../chat/providers/chat_provider.dart';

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
                              onPressed: () => Navigator.of(context).maybePop(),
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
                    : ListView(
                        padding: EdgeInsets.fromLTRB(
                          collapsed ? 6 : 8,
                          0,
                          collapsed ? 6 : 8,
                          16,
                        ),
                        children: [
                          for (final section in _groupSessions(sessions)) ...[
                            if (!collapsed)
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  8,
                                  10,
                                  8,
                                  4,
                                ),
                                child: Text(
                                  section.label,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ),
                            for (final session in section.sessions)
                              _SessionTile(
                                session: session,
                                selected:
                                    session.id == chatState.activeSessionId,
                                collapsed: collapsed,
                                onTap: () {
                                  ref
                                      .read(chatProvider.notifier)
                                      .selectSession(session.id);
                                  onSessionSelected?.call();
                                },
                                onPin: () {
                                  ref
                                      .read(chatProvider.notifier)
                                      .togglePinSession(session.id);
                                },
                                onRename: () => _showRenameDialog(
                                  context,
                                  ref,
                                  session,
                                ),
                                onDelete: () {
                                  ref
                                      .read(chatProvider.notifier)
                                      .deleteSession(session.id);
                                },
                              ),
                          ],
                        ],
                      ),
              ),
              const Divider(height: 1, color: AppColors.border),
              AccountPill(collapsed: collapsed, closeDrawerFirst: isDrawer),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showRenameDialog(
    BuildContext context,
    WidgetRef ref,
    ChatSession session,
  ) async {
    final controller = TextEditingController(text: session.title);
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: const Text('重命名会话'),
          content: TextField(
            controller: controller,
            autofocus: true,
            maxLength: 40,
            decoration: const InputDecoration(
              hintText: '输入新标题',
              counterText: '',
            ),
            onSubmitted: (value) => Navigator.of(ctx).pop(value),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(controller.text),
              child: const Text('保存'),
            ),
          ],
        );
      },
    );
    controller.dispose();
    if (result == null) return;
    ref.read(chatProvider.notifier).renameSession(session.id, result);
  }
}

class _SessionSection {
  const _SessionSection({required this.label, required this.sessions});

  final String label;
  final List<ChatSession> sessions;
}

List<_SessionSection> _groupSessions(List<ChatSession> sessions) {
  final now = DateTime.now();
  final todayStart = DateTime(now.year, now.month, now.day);
  final yesterdayStart = todayStart.subtract(const Duration(days: 1));
  final weekStart = todayStart.subtract(const Duration(days: 7));

  final pinned = <ChatSession>[];
  final today = <ChatSession>[];
  final yesterday = <ChatSession>[];
  final week = <ChatSession>[];
  final older = <ChatSession>[];

  for (final session in sessions) {
    if (session.pinned) {
      pinned.add(session);
      continue;
    }
    final t = session.updatedAt;
    if (!t.isBefore(todayStart)) {
      today.add(session);
    } else if (!t.isBefore(yesterdayStart)) {
      yesterday.add(session);
    } else if (!t.isBefore(weekStart)) {
      week.add(session);
    } else {
      older.add(session);
    }
  }

  return [
    if (pinned.isNotEmpty)
      _SessionSection(label: '置顶', sessions: pinned),
    if (today.isNotEmpty) _SessionSection(label: '今天', sessions: today),
    if (yesterday.isNotEmpty)
      _SessionSection(label: '昨天', sessions: yesterday),
    if (week.isNotEmpty) _SessionSection(label: '7天内', sessions: week),
    if (older.isNotEmpty) _SessionSection(label: '更早', sessions: older),
  ];
}

class _NewChatButton extends StatelessWidget {
  const _NewChatButton({required this.onPressed, this.collapsed = false});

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
    required this.onPin,
    required this.onRename,
    required this.onDelete,
    this.collapsed = false,
  });

  final ChatSession session;
  final bool selected;
  final bool collapsed;
  final VoidCallback onTap;
  final VoidCallback onPin;
  final VoidCallback onRename;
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
                  session.pinned
                      ? Icons.push_pin
                      : Icons.chat_bubble_outline,
                  size: 16,
                  color: selected ? AppColors.primary : AppColors.textSecondary,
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
            padding: const EdgeInsets.fromLTRB(10, 6, 2, 6),
            child: Row(
              children: [
                Icon(
                  session.pinned
                      ? Icons.push_pin
                      : Icons.chat_bubble_outline,
                  size: 16,
                  color: selected ? AppColors.primary : AppColors.textSecondary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    session.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                PopupMenuButton<_SessionAction>(
                  tooltip: '更多',
                  padding: EdgeInsets.zero,
                  icon: const Icon(
                    Icons.more_horiz,
                    size: 18,
                    color: AppColors.textSecondary,
                  ),
                  onSelected: (action) {
                    switch (action) {
                      case _SessionAction.pin:
                        onPin();
                      case _SessionAction.rename:
                        onRename();
                      case _SessionAction.delete:
                        onDelete();
                    }
                  },
                  itemBuilder: (context) => [
                    PopupMenuItem(
                      value: _SessionAction.pin,
                      child: Text(session.pinned ? '取消置顶' : '置顶'),
                    ),
                    const PopupMenuItem(
                      value: _SessionAction.rename,
                      child: Text('重命名'),
                    ),
                    const PopupMenuItem(
                      value: _SessionAction.delete,
                      child: Text('删除'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

enum _SessionAction { pin, rename, delete }
