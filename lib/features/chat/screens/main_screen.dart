import 'package:flutter/material.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../../sidebar/widgets/sidebar.dart';
import '../widgets/chat_area.dart';

/// Responsive shell:
/// - width < 800  → Drawer + chat
/// - width >= 800 → collapsible Sidebar + chat
class MainScreen extends StatefulWidget {
  const MainScreen({super.key});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  bool _sidebarCollapsed = false;

  void _toggleSidebar() {
    setState(() => _sidebarCollapsed = !_sidebarCollapsed);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isDesktop =
            constraints.maxWidth >= AppConstants.desktopBreakpoint;

        if (isDesktop) {
          return Scaffold(
            key: _scaffoldKey,
            backgroundColor: AppColors.background,
            body: Row(
              children: [
                Sidebar(
                  collapsed: _sidebarCollapsed,
                  onToggleCollapse: _toggleSidebar,
                ),
                const VerticalDivider(
                  width: 1,
                  thickness: 1,
                  color: AppColors.border,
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
          backgroundColor: AppColors.background,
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
  }
}
