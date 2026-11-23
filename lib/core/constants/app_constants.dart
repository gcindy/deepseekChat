/// App-wide layout and branding constants.
abstract final class AppConstants {
  static const String appName = 'DeepSeekChat';

  /// Breakpoint: mobile Drawer vs desktop fixed Sidebar.
  static const double desktopBreakpoint = 800;

  /// Fixed sidebar width on desktop.
  static const double sidebarWidth = 260;

  /// Collapsed sidebar (icon rail) width on desktop.
  static const double sidebarCollapsedWidth = 64;

  /// Max content width for readable chat column on wide screens.
  static const double chatContentMaxWidth = 780;

  static const String emptyGreeting = '嗨！今天想聊些什么？';
}
