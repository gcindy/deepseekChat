import 'package:flutter/painting.dart';

import '../models/chat_message.dart';
import '../models/chat_session.dart';

enum MessageSearchField {
  title,
  content,
  reasoning,
}

/// One keyword hit across chat history (ChatGPT / DeepSeek / 元宝 style).
class MessageSearchHit {
  const MessageSearchHit({
    required this.sessionId,
    required this.sessionTitle,
    required this.field,
    required this.snippet,
    required this.createdAt,
    this.messageId,
    this.start = 0,
    this.end = 0,
  });

  final String sessionId;
  final String sessionTitle;

  /// Null for title-only matches (open session, no message jump).
  final String? messageId;
  final MessageSearchField field;
  final int start;
  final int end;
  final String snippet;
  final DateTime createdAt;
}

abstract final class MessageSearch {
  /// Search titles + message bodies across [sessions] (newest sessions first).
  static List<MessageSearchHit> search({
    required List<ChatSession> sessions,
    required String query,
  }) {
    final needle = query.trim();
    if (needle.isEmpty) return const [];

    final pattern = RegExp(RegExp.escape(needle), caseSensitive: false);
    final sessionList = [...sessions]
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

    final ordered = <MessageSearchHit>[];
    for (final session in sessionList) {
      final sessionHits = <MessageSearchHit>[];
      var titleMatched = false;

      if (pattern.hasMatch(session.title)) {
        titleMatched = true;
        final match = pattern.firstMatch(session.title)!;
        sessionHits.add(
          MessageSearchHit(
            sessionId: session.id,
            sessionTitle: session.title,
            field: MessageSearchField.title,
            snippet: session.title,
            createdAt: session.updatedAt,
            start: match.start,
            end: match.end,
          ),
        );
      }

      for (final message in session.messages) {
        _collectFieldHits(
          hits: sessionHits,
          session: session,
          message: message,
          field: MessageSearchField.content,
          text: message.content,
          pattern: pattern,
        );
        final reasoning = message.reasoningContent;
        if (reasoning != null && reasoning.isNotEmpty) {
          _collectFieldHits(
            hits: sessionHits,
            session: session,
            message: message,
            field: MessageSearchField.reasoning,
            text: reasoning,
            pattern: pattern,
          );
        }
      }

      // Prefer message hits; keep a title row only when nothing else matched.
      if (titleMatched && sessionHits.length > 1) {
        sessionHits.removeWhere((h) => h.field == MessageSearchField.title);
      }

      sessionHits.sort((a, b) {
        final byTime = a.createdAt.compareTo(b.createdAt);
        if (byTime != 0) return byTime;
        final byField = a.field.index.compareTo(b.field.index);
        if (byField != 0) return byField;
        return a.start.compareTo(b.start);
      });
      ordered.addAll(sessionHits);
    }
    return ordered;
  }

  static void _collectFieldHits({
    required List<MessageSearchHit> hits,
    required ChatSession session,
    required ChatMessage message,
    required MessageSearchField field,
    required String text,
    required RegExp pattern,
  }) {
    if (text.isEmpty) return;
    for (final match in pattern.allMatches(text)) {
      hits.add(
        MessageSearchHit(
          sessionId: session.id,
          sessionTitle: session.title,
          messageId: message.id,
          field: field,
          start: match.start,
          end: match.end,
          snippet: _snippet(text, match.start, match.end),
          createdAt: message.createdAt,
        ),
      );
    }
  }

  static String _snippet(String text, int start, int end, {int radius = 36}) {
    final from = (start - radius).clamp(0, text.length);
    final to = (end + radius).clamp(0, text.length);
    var slice = text.substring(from, to).replaceAll(RegExp(r'\s+'), ' ');
    if (from > 0) slice = '…$slice';
    if (to < text.length) slice = '$slice…';
    return slice;
  }

  /// Build rich text with keyword highlights. [activeStart]/[activeEnd] mark
  /// the current occurrence (stronger background).
  static TextSpan highlightSpans({
    required String text,
    required String query,
    required TextStyle style,
    required Color highlightColor,
    required Color activeHighlightColor,
    int? activeStart,
    int? activeEnd,
  }) {
    final needle = query.trim();
    if (needle.isEmpty || text.isEmpty) {
      return TextSpan(text: text, style: style);
    }

    final pattern = RegExp(RegExp.escape(needle), caseSensitive: false);
    final matches = pattern.allMatches(text).toList(growable: false);
    if (matches.isEmpty) {
      return TextSpan(text: text, style: style);
    }

    final children = <InlineSpan>[];
    var cursor = 0;
    for (final match in matches) {
      if (match.start > cursor) {
        children.add(
          TextSpan(text: text.substring(cursor, match.start), style: style),
        );
      }
      final isActive =
          activeStart != null &&
          activeEnd != null &&
          match.start == activeStart &&
          match.end == activeEnd;
      children.add(
        TextSpan(
          text: text.substring(match.start, match.end),
          style: style.copyWith(
            backgroundColor: isActive ? activeHighlightColor : highlightColor,
            fontWeight: isActive ? FontWeight.w600 : style.fontWeight,
          ),
        ),
      );
      cursor = match.end;
    }
    if (cursor < text.length) {
      children.add(TextSpan(text: text.substring(cursor), style: style));
    }
    return TextSpan(children: children);
  }
}
