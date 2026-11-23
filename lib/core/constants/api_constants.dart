/// DeepSeek Chat Completions (OpenAI-compatible) defaults.
abstract final class ApiConstants {
  static const String baseUrl = String.fromEnvironment(
    'DEEPSEEK_BASE_URL',
    defaultValue: 'https://api.deepseek.com',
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

  static const String modelChat = 'deepseek-chat';
  static const String modelReasoner = 'deepseek-reasoner';

  /// Required when messages include Files API / vision content parts.
  static const String modelFlash = 'deepseek-flash';

  static const String hiveApiKey = 'deepseek_api_key';
}
