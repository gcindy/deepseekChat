import 'dart:ui' show Locale;

/// Builds DeepSeek `latest_reminder` content.
abstract final class UserMetadata {
  static const supportedLanguages = <String>{
    'English',
    '中文',
    '中文繁體',
    '中文香港',
    '日本語',
    '한국어',
    'français',
    'Deutsch',
    'español',
    'português',
    'русский',
    'TiếngViệt',
    'Indonesia',
  };

  static String buildContent({
    required DateTime at,
    required Locale locale,
    String location = '',
    String platform = 'App',
    String? languageOverride,
  }) {
    final date =
        '${at.year.toString().padLeft(4, '0')}-'
        '${at.month.toString().padLeft(2, '0')}-'
        '${at.day.toString().padLeft(2, '0')}';
    final language = _resolveLanguage(locale, languageOverride);
    final weekday = _weekdayLabel(at.weekday, language);
    final loc = location.trim();
    final plat = (platform == 'Web') ? 'Web' : 'App';
    return '$date,$weekday,$loc,$plat,$language';
  }

  static Map<String, dynamic> reminderMessage({
    required DateTime at,
    required Locale locale,
    String location = '',
    String platform = 'App',
    String? languageOverride,
  }) {
    return {
      'role': 'latest_reminder',
      'content': buildContent(
        at: at,
        locale: locale,
        location: location,
        platform: platform,
        languageOverride: languageOverride,
      ),
    };
  }

  static String _resolveLanguage(Locale locale, String? override) {
    final o = override?.trim();
    if (o != null && o.isNotEmpty && supportedLanguages.contains(o)) return o;
    final languageCode = locale.languageCode.toLowerCase();
    final script = locale.scriptCode?.toLowerCase();
    final country = locale.countryCode?.toUpperCase();
    if (languageCode == 'zh') {
      if (country == 'HK') return '中文香港';
      if (country == 'TW' || script == 'hant') return '中文繁體';
      return '中文';
    }
    switch (languageCode) {
      case 'en':
        return 'English';
      case 'ja':
        return '日本語';
      case 'ko':
        return '한국어';
      case 'fr':
        return 'français';
      case 'de':
        return 'Deutsch';
      case 'es':
        return 'español';
      case 'pt':
        return 'português';
      case 'ru':
        return 'русский';
      case 'vi':
        return 'TiếngViệt';
      case 'id':
        return 'Indonesia';
      default:
        return '中文';
    }
  }

  static String _weekdayLabel(int weekday, String language) {
    final isZh = language.startsWith('中文');
    if (isZh) {
      const labels = ['星期一', '星期二', '星期三', '星期四', '星期五', '星期六', '星期日'];
      return labels[weekday - 1];
    }
    const labels = [
      'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday',
    ];
    return labels[weekday - 1];
  }

  static String? sanitizeUserId(String? raw) {
    if (raw == null) return null;
    final cleaned = raw
        .trim()
        .replaceAll(RegExp(r'[^A-Za-z0-9_\-]'), '_')
        .replaceAll(RegExp(r'_+'), '_');
    if (cleaned.isEmpty) return null;
    return cleaned.length > 512 ? cleaned.substring(0, 512) : cleaned;
  }
}
