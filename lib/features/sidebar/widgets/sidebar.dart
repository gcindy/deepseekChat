import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/app_logo.dart';
import '../../auth/widgets/account_pill.dart';
import '../../chat/models/chat_group.dart';
import '../../chat/models/chat_session.dart';
import '../../chat/providers/chat_provider.dart';
import '../../chat/providers/message_search_provider.dart';
import '../../chat/providers/settings_provider.dart';
import '../../chat/services/session_share.dart';
import 'chat_history_search_panel.dart';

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

  void _openSearch(WidgetRef ref) {
    if (collapsed) {
      onToggleCollapse?.call();
    }
    ref.read(messageSearchProvider.notifier).open();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chatState = ref.watch(chatProvider);
    final sortMode = ref.watch(
      settingsProvider.select((s) => s.sessionSortMode),
    );
    final searchOpen =
        ref.watch(messageSearchProvider.select((s) => s.isOpen));
    final sessions = chatState.sessions;
    final groups = chatState.groups;
    final ungrouped = chatState.ungroupedSessions;
    // Keep expanded width while searching even if collapse was requested mid-flight.
    final effectivelyCollapsed = collapsed && !searchOpen;

    Widget buildBody(bool chromeCollapsed) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!searchOpen)
            Padding(
              padding: EdgeInsets.fromLTRB(
                chromeCollapsed ? 8 : 16,
                12,
                chromeCollapsed ? 8 : 12,
                8,
              ),
              child: chromeCollapsed
                  ? Center(
                      child: Tooltip(
                        message: '展开菜单',
                        child: Material(
                          color: Colors.transparent,
                          child: InkWell(
                            onTap: onToggleCollapse,
                            borderRadius: BorderRadius.circular(8),
                            child: const Padding(
                              padding: EdgeInsets.all(6),
                              child: AppLogo(size: 22),
                            ),
                          ),
                        ),
                      ),
                    )
                  : Row(
                      children: [
                        const AppLogo(size: 22),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            AppConstants.appName,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: AppColors.of(context).textPrimary,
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
          if (!searchOpen)
            Padding(
              padding: EdgeInsets.fromLTRB(
                chromeCollapsed ? 8 : 12,
                4,
                chromeCollapsed ? 8 : 12,
                8,
              ),
              child: Column(
                children: [
                  _NewChatButton(
                    collapsed: chromeCollapsed,
                    onPressed: () {
                      ref.read(messageSearchProvider.notifier).clearHighlight();
                      ref.read(chatProvider.notifier).createSession();
                      onSessionSelected?.call();
                    },
                  ),
                  const SizedBox(height: 8),
                  _SearchChatsButton(
                    collapsed: chromeCollapsed,
                    onPressed: () => _openSearch(ref),
                  ),
                ],
              ),
            ),
          if (!searchOpen && !chromeCollapsed)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: _NewGroupButton(
                      onPressed: () => _showCreateGroupDialog(context, ref),
                    ),
                  ),
                  const SizedBox(width: 8),
                  _SessionSortButton(
                    mode: sortMode,
                    onChanged: (mode) {
                      ref
                          .read(settingsProvider.notifier)
                          .setSessionSortMode(mode);
                    },
                  ),
                ],
              ),
            ),
          Expanded(
            child: searchOpen && !chromeCollapsed
                ? ChatHistorySearchPanel(
                    onResultSelected: onSessionSelected,
                  )
                : sessions.isEmpty && groups.isEmpty
                ? Center(
                    child: chromeCollapsed
                        ? const SizedBox.shrink()
                        : Text(
                            '暂无会话',
                            style: TextStyle(
                              color: AppColors.of(context).textSecondary,
                            ),
                          ),
                  )
                : CustomScrollView(
                    slivers: [
                      if (groups.isNotEmpty)
                        SliverPadding(
                          padding: EdgeInsets.fromLTRB(
                            chromeCollapsed ? 6 : 8,
                            0,
                            chromeCollapsed ? 6 : 8,
                            0,
                          ),
                          sliver: SliverReorderableList(
                            itemCount: groups.length,
                            onReorderItem: (oldIndex, newIndex) {
                              ref
                                  .read(chatProvider.notifier)
                                  .reorderGroups(oldIndex, newIndex);
                            },
                            itemBuilder: (context, index) {
                              final group = groups[index];
                              final groupSessions = sortSessionsForDisplay(
                                chatState.sessionsInGroup(group.id),
                                sortMode,
                              );
                              return _GroupBlock(
                                key: ValueKey(group.id),
                                index: index,
                                group: group,
                                sessions: groupSessions,
                                activeSessionId: chatState.activeSessionId,
                                groups: groups,
                                collapsed: chromeCollapsed,
                                enableReorder:
                                    !chromeCollapsed && groups.length > 1,
                                onToggle: () {
                                  ref
                                      .read(chatProvider.notifier)
                                      .toggleGroupExpanded(group.id);
                                },
                                onNewChat: () {
                                  ref
                                      .read(chatProvider.notifier)
                                      .createSession(groupId: group.id);
                                  onSessionSelected?.call();
                                },
                                onRename: () => _showRenameGroupDialog(
                                  context,
                                  ref,
                                  group,
                                ),
                                onDelete: () =>
                                    _confirmDeleteGroup(context, ref, group),
                                onSelectSession: (session) {
                                  ref
                                      .read(messageSearchProvider.notifier)
                                      .clearHighlight();
                                  ref
                                      .read(chatProvider.notifier)
                                      .selectSession(session.id);
                                  onSessionSelected?.call();
                                },
                                onPin: (session) {
                                  ref
                                      .read(chatProvider.notifier)
                                      .togglePinSession(session.id);
                                },
                                onRenameSession: (session) =>
                                    _showRenameDialog(context, ref, session),
                                onShare: (session) =>
                                    SessionShare.copyTranscript(
                                      context,
                                      session,
                                    ),
                                onDeleteSession: (session) =>
                                    _confirmDeleteSession(
                                      context,
                                      ref,
                                      session,
                                    ),
                                onMoveToGroup: (session, groupId) {
                                  ref
                                      .read(chatProvider.notifier)
                                      .moveSessionToGroup(
                                        session.id,
                                        groupId,
                                      );
                                },
                                onCreateGroupAndMove: (session) =>
                                    _showCreateGroupDialog(
                                      context,
                                      ref,
                                      moveSessionId: session.id,
                                    ),
                              );
                            },
                          ),
                        ),
                      if (ungrouped.isNotEmpty)
                        SliverPadding(
                          padding: EdgeInsets.fromLTRB(
                            chromeCollapsed ? 6 : 8,
                            0,
                            chromeCollapsed ? 6 : 8,
                            16,
                          ),
                          sliver: SliverList(
                            delegate: SliverChildListDelegate([
                              if (!chromeCollapsed)
                                Padding(
                                  padding: EdgeInsets.fromLTRB(
                                    8,
                                    groups.isNotEmpty ? 12 : 4,
                                    8,
                                    4,
                                  ),
                                  child: Text(
                                    '历史会话',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.of(
                                        context,
                                      ).textSecondary,
                                    ),
                                  ),
                                ),
                              for (final section
                                  in sectionSessions(ungrouped, sortMode)) ...[
                                if (!chromeCollapsed &&
                                    section.label.isNotEmpty)
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      8,
                                      10,
                                      8,
                                      4,
                                    ),
                                    child: Text(
                                      section.label,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: AppColors.of(
                                          context,
                                        ).textSecondary,
                                      ),
                                    ),
                                  ),
                                for (final session in section.sessions)
                                  _SessionTile(
                                    session: session,
                                    selected:
                                        session.id == chatState.activeSessionId,
                                    collapsed: chromeCollapsed,
                                    groups: groups,
                                    onTap: () {
                                      ref
                                          .read(messageSearchProvider.notifier)
                                          .clearHighlight();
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
                                    onShare: () => SessionShare.copyTranscript(
                                      context,
                                      session,
                                    ),
                                    onDelete: () => _confirmDeleteSession(
                                      context,
                                      ref,
                                      session,
                                    ),
                                    onMoveToGroup: (groupId) {
                                      ref
                                          .read(chatProvider.notifier)
                                          .moveSessionToGroup(
                                            session.id,
                                            groupId,
                                          );
                                    },
                                    onCreateGroupAndMove: () =>
                                        _showCreateGroupDialog(
                                          context,
                                          ref,
                                          moveSessionId: session.id,
                                        ),
                                  ),
                              ],
                            ]),
                          ),
                        ),
                    ],
                  ),
          ),
          if (!searchOpen) ...[
            Divider(height: 1, color: AppColors.of(context).border),
            AccountPill(
              collapsed: chromeCollapsed,
              closeDrawerFirst: isDrawer,
            ),
            const SizedBox(height: 8),
          ],
        ],
      );
    }

    return Material(
      color: AppColors.of(context).sidebarBg,
      child: SafeArea(
        child: isDrawer
            ? buildBody(false)
            : _SidebarSlideShell(
                collapsed: effectivelyCollapsed,
                builder: buildBody,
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

  Future<void> _showCreateGroupDialog(
    BuildContext context,
    WidgetRef ref, {
    String? moveSessionId,
  }) async {
    final controller = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: const Text('新建分组'),
          content: TextField(
            controller: controller,
            autofocus: true,
            maxLength: 24,
            decoration: const InputDecoration(
              hintText: '例如：工作、学习、项目…',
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
              child: const Text('创建'),
            ),
          ],
        );
      },
    );
    controller.dispose();
    if (result == null) return;
    final groupId = ref.read(chatProvider.notifier).createGroup(result);
    if (groupId != null && moveSessionId != null) {
      ref.read(chatProvider.notifier).moveSessionToGroup(moveSessionId, groupId);
    }
  }

  Future<void> _showRenameGroupDialog(
    BuildContext context,
    WidgetRef ref,
    ChatGroup group,
  ) async {
    final controller = TextEditingController(text: group.name);
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: const Text('重命名分组'),
          content: TextField(
            controller: controller,
            autofocus: true,
            maxLength: 24,
            decoration: const InputDecoration(
              hintText: '输入分组名称',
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
    ref.read(chatProvider.notifier).renameGroup(group.id, result);
  }

  Future<void> _confirmDeleteGroup(
    BuildContext context,
    WidgetRef ref,
    ChatGroup group,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: const Text('删除分组'),
          content: Text(
            '确定删除「${group.name}」？分组内的会话会移回历史列表，不会被删除。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('删除'),
            ),
          ],
        );
      },
    );
    if (confirmed != true) return;
    ref.read(chatProvider.notifier).deleteGroup(group.id);
  }

  Future<void> _confirmDeleteSession(
    BuildContext context,
    WidgetRef ref,
    ChatSession session,
  ) async {
    final title = session.title.trim().isEmpty ? '未命名会话' : session.title;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: const Text('删除会话'),
          content: Text('确定删除「$title」？此操作不可撤销。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFDC2626),
              ),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('删除'),
            ),
          ],
        );
      },
    );
    if (confirmed != true) return;
    ref.read(chatProvider.notifier).deleteSession(session.id);
  }
}

class _SessionSortButton extends StatelessWidget {
  const _SessionSortButton({
    required this.mode,
    required this.onChanged,
  });

  final SessionSortMode mode;
  final ValueChanged<SessionSortMode> onChanged;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      child: PopupMenuButton<SessionSortMode>(
        tooltip: '会话排序：${mode.label}',
        initialValue: mode,
        onSelected: onChanged,
        padding: EdgeInsets.zero,
        itemBuilder: (context) => [
          for (final option in SessionSortMode.values)
            CheckedPopupMenuItem(
              value: option,
              checked: option == mode,
              child: Text(option.label),
            ),
        ],
        child: Container(
          height: 36,
          width: 36,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppColors.of(context).border),
          ),
          child: Icon(
            Icons.sort,
            size: 18,
            color: AppColors.of(context).textSecondary,
          ),
        ),
      ),
    );
  }
}

class _GroupBlock extends StatelessWidget {
  const _GroupBlock({
    super.key,
    required this.index,
    required this.group,
    required this.sessions,
    required this.activeSessionId,
    required this.groups,
    required this.collapsed,
    required this.enableReorder,
    required this.onToggle,
    required this.onNewChat,
    required this.onRename,
    required this.onDelete,
    required this.onSelectSession,
    required this.onPin,
    required this.onRenameSession,
    required this.onShare,
    required this.onDeleteSession,
    required this.onMoveToGroup,
    required this.onCreateGroupAndMove,
  });

  final int index;
  final ChatGroup group;
  final List<ChatSession> sessions;
  final String? activeSessionId;
  final List<ChatGroup> groups;
  final bool collapsed;
  final bool enableReorder;
  final VoidCallback onToggle;
  final VoidCallback onNewChat;
  final VoidCallback onRename;
  final VoidCallback onDelete;
  final ValueChanged<ChatSession> onSelectSession;
  final ValueChanged<ChatSession> onPin;
  final ValueChanged<ChatSession> onRenameSession;
  final ValueChanged<ChatSession> onShare;
  final ValueChanged<ChatSession> onDeleteSession;
  final void Function(ChatSession session, String? groupId) onMoveToGroup;
  final ValueChanged<ChatSession> onCreateGroupAndMove;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _GroupHeader(
          group: group,
          collapsed: collapsed,
          sessionCount: sessions.length,
          reorderIndex: enableReorder ? index : null,
          onToggle: onToggle,
          onNewChat: onNewChat,
          onRename: onRename,
          onDelete: onDelete,
        ),
        if (group.expanded || collapsed)
          for (final session in sessions)
            _SessionTile(
              session: session,
              selected: session.id == activeSessionId,
              collapsed: collapsed,
              indented: !collapsed,
              groups: groups,
              onTap: () => onSelectSession(session),
              onPin: () => onPin(session),
              onRename: () => onRenameSession(session),
              onShare: () => onShare(session),
              onDelete: () => onDeleteSession(session),
              onMoveToGroup: (groupId) => onMoveToGroup(session, groupId),
              onCreateGroupAndMove: () => onCreateGroupAndMove(session),
            ),
      ],
    );
  }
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
          color: AppColors.of(context).surface,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            onTap: onPressed,
            borderRadius: BorderRadius.circular(12),
            child: Container(
              height: 42,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.of(context).border),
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
        color: AppColors.of(context).surface,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            height: 42,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.of(context).border),
            ),
            child: Row(
              children: [
                const Icon(Icons.add, size: 18, color: AppColors.primary),
                const SizedBox(width: 8),
                Text(
                  '开启新对话',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: AppColors.of(context).textPrimary,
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

class _SearchChatsButton extends StatelessWidget {
  const _SearchChatsButton({
    required this.onPressed,
    this.collapsed = false,
  });

  final VoidCallback onPressed;
  final bool collapsed;

  static String get _label {
    switch (defaultTargetPlatform) {
      case TargetPlatform.macOS:
        return '搜索聊天 (⌘K)';
      case TargetPlatform.windows:
      case TargetPlatform.linux:
        return '搜索聊天 (Ctrl+K)';
      default:
        return '搜索聊天';
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final label = _label;

    if (collapsed) {
      return Tooltip(
        message: label,
        child: Material(
          color: colors.surface,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            onTap: onPressed,
            borderRadius: BorderRadius.circular(12),
            child: Container(
              height: 42,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: colors.border),
              ),
              child: Icon(Icons.search, size: 18, color: colors.textSecondary),
            ),
          ),
        ),
      );
    }

    return Tooltip(
      message: label,
      child: Material(
        color: colors.surface,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            height: 42,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: colors.border),
            ),
            child: Row(
              children: [
                Icon(Icons.search, size: 18, color: colors.textSecondary),
                const SizedBox(width: 8),
                Text(
                  '搜索聊天',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary,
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

class _NewGroupButton extends StatelessWidget {
  const _NewGroupButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppColors.of(context).border),
          ),
          child: Row(
            children: [
              Icon(
                Icons.create_new_folder_outlined,
                size: 16,
                color: AppColors.of(context).textSecondary,
              ),
              SizedBox(width: 8),
              Text(
                '新建分组',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: AppColors.of(context).textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GroupHeader extends StatelessWidget {
  const _GroupHeader({
    required this.group,
    required this.sessionCount,
    required this.onToggle,
    required this.onNewChat,
    required this.onRename,
    required this.onDelete,
    this.collapsed = false,
    this.reorderIndex,
  });

  final ChatGroup group;
  final int sessionCount;
  final bool collapsed;
  final int? reorderIndex;
  final VoidCallback onToggle;
  final VoidCallback onNewChat;
  final VoidCallback onRename;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    if (collapsed) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Tooltip(
          message: group.name,
          child: Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            child: InkWell(
              onTap: onToggle,
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                height: 40,
                child: Icon(
                  Icons.folder_outlined,
                  size: 16,
                  color: AppColors.of(context).textSecondary,
                ),
              ),
            ),
          ),
        ),
      );
    }

    final dragHandle = reorderIndex == null
        ? null
        : ReorderableDragStartListener(
            index: reorderIndex!,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Tooltip(
                message: '拖拽调整分组顺序',
                child: Icon(
                  Icons.drag_indicator,
                  size: 18,
                  color: AppColors.of(context).textSecondary,
                ),
              ),
            ),
          );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          onTap: onToggle,
          borderRadius: BorderRadius.circular(10),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(2, 4, 2, 4),
            child: Row(
              children: [
                ?dragHandle,
                Icon(
                  group.expanded
                      ? Icons.expand_more
                      : Icons.chevron_right,
                  size: 18,
                  color: AppColors.of(context).textSecondary,
                ),
                const SizedBox(width: 2),
                Icon(
                  group.expanded
                      ? Icons.folder_open_outlined
                      : Icons.folder_outlined,
                  size: 16,
                  color: AppColors.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    group.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.of(context).textPrimary,
                    ),
                  ),
                ),
                if (sessionCount > 0)
                  Padding(
                    padding: const EdgeInsets.only(right: 2),
                    child: Text(
                      '$sessionCount',
                      style: TextStyle(
                        fontSize: 11,
                        color: AppColors.of(context).textSecondary,
                      ),
                    ),
                  ),
                PopupMenuButton<_GroupAction>(
                  tooltip: '更多',
                  padding: EdgeInsets.zero,
                  icon: Icon(
                    Icons.more_horiz,
                    size: 18,
                    color: AppColors.of(context).textSecondary,
                  ),
                  onSelected: (action) {
                    switch (action) {
                      case _GroupAction.newChat:
                        onNewChat();
                      case _GroupAction.rename:
                        onRename();
                      case _GroupAction.delete:
                        onDelete();
                    }
                  },
                  itemBuilder: (context) => const [
                    PopupMenuItem(
                      value: _GroupAction.newChat,
                      child: Text('在分组中新建对话'),
                    ),
                    PopupMenuItem(
                      value: _GroupAction.rename,
                      child: Text('重命名'),
                    ),
                    PopupMenuItem(
                      value: _GroupAction.delete,
                      child: Text('删除分组'),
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

class _SessionTile extends StatelessWidget {
  const _SessionTile({
    required this.session,
    required this.selected,
    required this.onTap,
    required this.onPin,
    required this.onRename,
    required this.onShare,
    required this.onDelete,
    required this.onMoveToGroup,
    required this.onCreateGroupAndMove,
    required this.groups,
    this.collapsed = false,
    this.indented = false,
  });

  final ChatSession session;
  final bool selected;
  final bool collapsed;
  final bool indented;
  final List<ChatGroup> groups;
  final VoidCallback onTap;
  final VoidCallback onPin;
  final VoidCallback onRename;
  final VoidCallback onShare;
  final VoidCallback onDelete;
  final ValueChanged<String?> onMoveToGroup;
  final VoidCallback onCreateGroupAndMove;

  @override
  Widget build(BuildContext context) {
    if (collapsed) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Tooltip(
          message: session.title,
          child: Material(
            color: selected ? AppColors.of(context).hover : Colors.transparent,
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
                  color: selected ? AppColors.primary : AppColors.of(context).textSecondary,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: EdgeInsets.fromLTRB(indented ? 14 : 0, 2, 0, 2),
      child: Material(
        color: selected ? AppColors.of(context).hover : Colors.transparent,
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
                  color: selected ? AppColors.primary : AppColors.of(context).textSecondary,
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
                      color: AppColors.of(context).textPrimary,
                    ),
                  ),
                ),
                PopupMenuButton<_SessionMenuValue>(
                  tooltip: '更多',
                  padding: EdgeInsets.zero,
                  icon: Icon(
                    Icons.more_horiz,
                    size: 18,
                    color: AppColors.of(context).textSecondary,
                  ),
                  onSelected: (value) {
                    switch (value.action) {
                      case _SessionAction.pin:
                        onPin();
                      case _SessionAction.rename:
                        onRename();
                      case _SessionAction.share:
                        onShare();
                      case _SessionAction.delete:
                        onDelete();
                      case _SessionAction.moveToGroup:
                        onMoveToGroup(value.groupId);
                      case _SessionAction.createGroup:
                        onCreateGroupAndMove();
                      case _SessionAction.removeFromGroup:
                        onMoveToGroup(null);
                    }
                  },
                  itemBuilder: (context) {
                    final items = <PopupMenuEntry<_SessionMenuValue>>[
                      PopupMenuItem(
                        value: const _SessionMenuValue(_SessionAction.pin),
                        child: Text(session.pinned ? '取消置顶' : '置顶'),
                      ),
                      const PopupMenuItem(
                        value: _SessionMenuValue(_SessionAction.rename),
                        child: Text('重命名'),
                      ),
                      const PopupMenuItem(
                        value: _SessionMenuValue(_SessionAction.share),
                        child: Text('分享会话'),
                      ),
                    ];

                    if (groups.isNotEmpty) {
                      items.add(
                        const PopupMenuDivider(),
                      );
                      for (final group in groups) {
                        final isCurrent = session.groupId == group.id;
                        items.add(
                          PopupMenuItem(
                            value: _SessionMenuValue(
                              _SessionAction.moveToGroup,
                              groupId: group.id,
                            ),
                            enabled: !isCurrent,
                            child: Text(
                              isCurrent ? '已在「${group.name}」' : '移至「${group.name}」',
                            ),
                          ),
                        );
                      }
                    }

                    items.add(
                      const PopupMenuItem(
                        value: _SessionMenuValue(_SessionAction.createGroup),
                        child: Text('新建分组并移入'),
                      ),
                    );

                    if (session.groupId != null) {
                      items.add(
                        const PopupMenuItem(
                          value: _SessionMenuValue(
                            _SessionAction.removeFromGroup,
                          ),
                          child: Text('移出分组'),
                        ),
                      );
                    }

                    items.addAll(const [
                      PopupMenuDivider(),
                      PopupMenuItem(
                        value: _SessionMenuValue(_SessionAction.delete),
                        child: Text('删除'),
                      ),
                    ]);

                    return items;
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

enum _SessionAction {
  pin,
  rename,
  share,
  delete,
  moveToGroup,
  createGroup,
  removeFromGroup,
}

class _SessionMenuValue {
  const _SessionMenuValue(this.action, {this.groupId});

  final _SessionAction action;
  final String? groupId;
}

enum _GroupAction { newChat, rename, delete }

/// Gently slides sidebar width; keeps expanded chrome clipped until near the end.
class _SidebarSlideShell extends StatefulWidget {
  const _SidebarSlideShell({
    required this.collapsed,
    required this.builder,
  });

  final bool collapsed;
  final Widget Function(bool chromeCollapsed) builder;

  @override
  State<_SidebarSlideShell> createState() => _SidebarSlideShellState();
}

class _SidebarSlideShellState extends State<_SidebarSlideShell>
    with SingleTickerProviderStateMixin {
  static const _duration = Duration(milliseconds: 480);
  static const _curve = Curves.easeInOutCubic;
  /// Switch to icon-rail chrome only after most of the slide has played.
  static const _chromeCollapseAt = 0.84;

  late final AnimationController _controller;
  late final Animation<double> _width;
  late bool _chromeCollapsed;

  @override
  void initState() {
    super.initState();
    _chromeCollapsed = widget.collapsed;
    _controller = AnimationController(
      vsync: this,
      duration: _duration,
      value: widget.collapsed ? 1 : 0,
    );
    _width = Tween<double>(
      begin: AppConstants.sidebarWidth,
      end: AppConstants.sidebarCollapsedWidth,
    ).animate(CurvedAnimation(parent: _controller, curve: _curve));
    _controller.addListener(_syncChrome);
  }

  @override
  void didUpdateWidget(covariant _SidebarSlideShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.collapsed == oldWidget.collapsed) return;
    if (widget.collapsed) {
      _controller.forward();
    } else {
      // Reveal expanded chrome first so content can slide into view.
      if (_chromeCollapsed) {
        setState(() => _chromeCollapsed = false);
      }
      _controller.reverse();
    }
  }

  void _syncChrome() {
    final next = widget.collapsed && _controller.value >= _chromeCollapseAt;
    if (next != _chromeCollapsed) {
      setState(() => _chromeCollapsed = next);
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_syncChrome);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final contentWidth = _chromeCollapsed
        ? AppConstants.sidebarCollapsedWidth
        : AppConstants.sidebarWidth;

    return LayoutBuilder(
      builder: (context, constraints) {
        return AnimatedBuilder(
          animation: _width,
          builder: (context, child) {
            return SizedBox(
              width: _width.value,
              height: constraints.maxHeight,
              child: ClipRect(
                child: OverflowBox(
                  alignment: Alignment.topLeft,
                  minWidth: contentWidth,
                  maxWidth: contentWidth,
                  minHeight: constraints.maxHeight,
                  maxHeight: constraints.maxHeight,
                  child: SizedBox(
                    width: contentWidth,
                    height: constraints.maxHeight,
                    child: child,
                  ),
                ),
              ),
            );
          },
          child: widget.builder(_chromeCollapsed),
        );
      },
    );
  }
}
