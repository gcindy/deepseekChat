/// App-wide layout and branding constants.
abstract final class AppConstants {
  static const String baseAppName = 'DeepSeekChat';

  /// Build channel: `dev` (default) or `prod`.
  /// Pass `--dart-define=APP_CHANNEL=prod` for the shipping display name.
  static const String appChannel =
      String.fromEnvironment('APP_CHANNEL', defaultValue: 'dev');

  static const bool isProd = appChannel == 'prod';

  /// Dev/test → `DeepSeekChat（开发版）`; production → `DeepSeekChat`.
  static const String appName =
      isProd ? baseAppName : '$baseAppName（开发版）';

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
