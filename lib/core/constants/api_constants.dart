/// DeepSeek Chat Completions (OpenAI-compatible) defaults.
abstract final class ApiConstants {
  static const String baseUrl = String.fromEnvironment(
    'DEEPSEEK_BASE_URL',
    defaultValue: 'https://api.deepseek.com',
  );

  /// DeepSeek Platform (account login / wallet), distinct from OpenAPI base.
  static const String platformBaseUrl = String.fromEnvironment(
    'DEEPSEEK_PLATFORM_BASE_URL',
    defaultValue: 'https://platform.deepseek.com',
  );

  /// Prefer `--dart-define=DEEPSEEK_API_KEY=sk-...` for CI / local run.
  static const String apiKeyFromEnv = String.fromEnvironment(
    'DEEPSEEK_API_KEY',
    defaultValue: '',
  );

  static const String chatCompletionsPath = '/chat/completions';
  static const String userBalancePath = '/user/balance';
  static const String filesPath = '/files';
  static const String asrPath = '/v1/tools/asr';
  static const String ttsPath = '/v1/tools/tts';
  static const String ttsVoiceId = 'stella';

  /// Beta Chat Completions host for [prefix] continuation.
  ///
  /// DeepSeek requires `base_url=…/beta` when the last assistant message
  /// sets `"prefix": true`. Custom [baseUrl] values get `/beta` appended
  /// unless they already end with it.
  static String get betaChatCompletionsUrl {
    final root = baseUrl.replaceAll(RegExp(r'/+$'), '');
    final betaRoot = root.endsWith('/beta') ? root : '$root/beta';
    return '$betaRoot$chatCompletionsPath';
  }

  /// Platform account auth.
  static const String platformLoginPath = '/auth-api/v0/users/login';
  static const String platformLoginBySmsPath =
      '/auth-api/v0/users/login_by_mobile_sms';
  static const String platformCreateSmsCodePath =
      '/auth-api/v0/users/create_sms_verification_code';
  static const String platformCreateEmailCodePath =
      '/auth-api/v0/users/create_email_verification_code';
  static const String platformLogoutPath = '/auth-api/v0/users/logout';
  static const String platformCurrentUserPath = '/auth-api/v0/users/current';
  static const String platformUserSummaryPath = '/api/v0/users/get_user_summary';
  static const String platformSignInUrl = 'https://platform.deepseek.com/sign_in';
  static const String platformWechatAppId = 'wx335255e1b73f9e52';
  static const String platformWechatCallbackPath =
      '/auth-api/v0/users/oauth/wechat/callback';

  static const String modelChat = 'deepseek-chat';
  static const String modelReasoner = 'deepseek-reasoner';

  /// Required when messages include Files API / vision content parts.
  static const String modelFlash = 'deepseek-flash';

  static const String hiveApiKey = 'deepseek_api_key';
  static const String hiveDeviceId = 'deepseek_device_id';
  static const String hiveBoundUser = 'bound_user';

  /// Content safety: `safety_check.level = high` when enabled.
  static const String hiveSafetyCheck = 'safety_check_enabled';

  /// Inject `latest_reminder` metadata before each user turn.
  static const String hiveUserMetadata = 'user_metadata_enabled';

  /// Optional city / region for latest_reminder (may be empty).
  static const String hiveUserLocation = 'user_metadata_location';

  /// Show pre-send cost estimate + per-message usage footer.
  static const String hiveShowCostEstimate = 'show_cost_estimate';

  /// Appearance: `system` | `light` | `dark`.
  static const String hiveThemeMode = 'theme_mode';

  /// Sidebar session list sort: `time` | `name` | `model`.
  static const String hiveSessionSortMode = 'session_sort_mode';
}
