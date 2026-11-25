import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/chat_message.dart';
import '../models/chat_session.dart';

/// Formats and shares the active branch of a [ChatSession].
abstract final class SessionShare {
  /// Markdown transcript of [session.visibleMessages] (active branch only).
  static String toMarkdown(ChatSession session) {
    final buf = StringBuffer();
    final title = session.title.trim().isEmpty ? '未命名会话' : session.title.trim();
    buf.writeln('# $title');
    buf.writeln();

    var wroteBody = false;
    for (final message in session.visibleMessages) {
      final block = _formatMessage(message);
      if (block == null) continue;
      if (wroteBody) buf.writeln();
      buf.writeln(block);
      wroteBody = true;
    }

    return buf.toString().trimRight();
  }

  /// Copies the visible transcript to the clipboard and shows a SnackBar.
  /// Returns `false` when there is nothing to share.
  static Future<bool> copyTranscript(
    BuildContext context,
    ChatSession session,
  ) async {
    final text = toMarkdown(session);
    final hasBody = session.visibleMessages.any(_hasShareableBody);
    if (!hasBody) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('暂无内容可分享'),
            duration: Duration(seconds: 1),
          ),
        );
      }
      return false;
    }

    await Clipboard.setData(ClipboardData(text: text));
    if (!context.mounted) return true;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('会话已复制到剪贴板'),
        duration: Duration(seconds: 1),
      ),
    );
    return true;
  }

  static String? _formatMessage(ChatMessage message) {
    if (!_hasShareableBody(message)) return null;

    final label = message.isSummary
        ? '摘要'
        : switch (message.role) {
            ChatRole.user => '用户',
            ChatRole.assistant => '助手',
            ChatRole.system => '系统',
          };

    final buf = StringBuffer('**$label**');
    final content = message.content.trim();
    if (content.isNotEmpty) {
      buf.writeln();
      buf.write(content);
    }

    if (message.hasAttachments) {
      buf.writeln();
      for (final attachment in message.attachments) {
        buf.writeln();
        buf.write('- 附件：${attachment.name}');
      }
    }

    return buf.toString();
  }

  static bool _hasShareableBody(ChatMessage message) {
    if (message.role == ChatRole.system && !message.isSummary) {
      return message.content.trim().isNotEmpty;
    }
    return message.content.trim().isNotEmpty || message.hasAttachments;
  }
}
