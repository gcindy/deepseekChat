import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../../sidebar/widgets/sidebar.dart';
import '../providers/chat_provider.dart';
import '../providers/message_search_provider.dart';
import '../widgets/chat_area.dart';

/// Responsive shell:
/// - width < 800  → Drawer + chat
/// - width >= 800 → collapsible Sidebar + chat
class MainScreen extends ConsumerStatefulWidget {
  const MainScreen({super.key});

  @override
  ConsumerState<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends ConsumerState<MainScreen> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  bool _sidebarCollapsed = false;

  static bool get _isDesktopOs {
    switch (defaultTargetPlatform) {
      case TargetPlatform.macOS:
      case TargetPlatform.windows:
      case TargetPlatform.linux:
        return true;
      default:
        return false;
    }
  }

  void _toggleSidebar() {
    setState(() => _sidebarCollapsed = !_sidebarCollapsed);
  }

  void _createNewSession() {
    ref.read(chatProvider.notifier).createSession();
  }

  void _openChatHistorySearch() {
    if (_sidebarCollapsed) {
      setState(() => _sidebarCollapsed = false);
    }
    // Mobile / narrow layout: open the history drawer first.
    _scaffoldKey.currentState?.openDrawer();
    ref.read(messageSearchProvider.notifier).open();
  }

  @override
  Widget build(BuildContext context) {
    final shell = LayoutBuilder(
      builder: (context, constraints) {
        final isDesktop =
            constraints.maxWidth >= AppConstants.desktopBreakpoint;

        if (isDesktop) {
          return Scaffold(
            key: _scaffoldKey,
            backgroundColor: AppColors.of(context).background,
            body: Row(
              children: [
                Sidebar(
                  collapsed: _sidebarCollapsed,
                  onToggleCollapse: _toggleSidebar,
                ),
                VerticalDivider(
                  width: 1,
                  thickness: 1,
                  color: AppColors.of(context).border,
                ),
                Expanded(
                  child: ChatArea(
                    showMenuButton: _sidebarCollapsed,
                    showSettingsButton: false,
                    menuTooltip: '展开菜单',
                    onMenuPressed: _toggleSidebar,
                  ),
                ),
              ],
            ),
          );
        }

        return Scaffold(
          key: _scaffoldKey,
          backgroundColor: AppColors.of(context).background,
          drawer: Drawer(
            width: AppConstants.sidebarWidth + 20,
            child: Sidebar(
              isDrawer: true,
              onSessionSelected: () {
                Navigator.of(context).maybePop();
              },
            ),
          ),
          body: ChatArea(
            showMenuButton: true,
            onMenuPressed: () => _scaffoldKey.currentState?.openDrawer(),
          ),
        );
      },
    );

    if (!_isDesktopOs) return shell;

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyN, meta: true):
            _createNewSession,
        const SingleActivator(LogicalKeyboardKey.keyN, control: true):
            _createNewSession,
        const SingleActivator(LogicalKeyboardKey.keyK, meta: true):
            _openChatHistorySearch,
        const SingleActivator(LogicalKeyboardKey.keyK, control: true):
            _openChatHistorySearch,
      },
      child: Focus(autofocus: true, child: shell),
    );
  }
}
