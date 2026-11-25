/// Detects http(s) URLs in free-form composer text.
///
/// Only scheme-qualified links are matched to avoid false positives on bare
/// domains (e.g. `example.com`, email-like tokens).
final RegExp httpUrlPattern = RegExp(
  r'''https?://[^\s<>\[\]()"'`]+''',
  caseSensitive: false,
);

bool textContainsHttpUrl(String text) => httpUrlPattern.hasMatch(text);
