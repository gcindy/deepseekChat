import 'package:flutter/material.dart';
import 'package:flutter_highlight/flutter_highlight.dart';
import 'package:flutter_highlight/themes/github.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:markdown/markdown.dart' as md;

import '../../../core/theme/app_theme.dart';

/// Renders assistant Markdown with fenced-code highlighting.
class MarkdownContent extends StatelessWidget {
  const MarkdownContent({
    super.key,
    required this.data,
    this.selectable = true,
  });

  final String data;
  final bool selectable;

  @override
  Widget build(BuildContext context) {
    if (data.trim().isEmpty) {
      return const SizedBox.shrink();
    }

    final sheet = MarkdownStyleSheet.fromTheme(Theme.of(context)).copyWith(
      p: const TextStyle(
        fontSize: 15,
        height: 1.55,
        color: AppColors.textPrimary,
      ),
      h1: const TextStyle(
        fontSize: 22,
        height: 1.3,
        fontWeight: FontWeight.w700,
        color: AppColors.textPrimary,
      ),
      h2: const TextStyle(
        fontSize: 18,
        height: 1.35,
        fontWeight: FontWeight.w700,
        color: AppColors.textPrimary,
      ),
      h3: const TextStyle(
        fontSize: 16,
        height: 1.4,
        fontWeight: FontWeight.w600,
        color: AppColors.textPrimary,
      ),
      h1Padding: const EdgeInsets.only(top: 18, bottom: 8),
      h2Padding: const EdgeInsets.only(top: 16, bottom: 6),
      h3Padding: const EdgeInsets.only(top: 14, bottom: 6),
      pPadding: const EdgeInsets.only(bottom: 8),
      listBullet: const TextStyle(
        fontSize: 15,
        height: 1.45,
        color: AppColors.textPrimary,
      ),
      listIndent: 22,
      orderedListAlign: WrapAlignment.start,
      unorderedListAlign: WrapAlignment.start,
      code: const TextStyle(
        fontFamily: 'monospace',
        fontSize: 13,
        backgroundColor: AppColors.inputFill,
        color: AppColors.textPrimary,
      ),
      blockquoteDecoration: BoxDecoration(
        color: AppColors.inputFill,
        borderRadius: const BorderRadius.only(
          topRight: Radius.circular(8),
          bottomRight: Radius.circular(8),
        ),
        border: const Border(
          left: BorderSide(color: AppColors.primary, width: 3),
        ),
      ),
      blockquotePadding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      horizontalRuleDecoration: const BoxDecoration(
        border: Border(
          top: BorderSide(color: AppColors.border, width: 1),
        ),
      ),
      tableHead: const TextStyle(
        fontSize: 13.5,
        fontWeight: FontWeight.w600,
        color: AppColors.textPrimary,
      ),
      tableBody: const TextStyle(
        fontSize: 13.5,
        height: 1.4,
        color: AppColors.textPrimary,
      ),
      tableHeadAlign: TextAlign.left,
      tableBorder: TableBorder(
        horizontalInside: BorderSide(
          color: AppColors.border.withValues(alpha: 0.7),
          width: 1,
        ),
        verticalInside: BorderSide.none,
        top: BorderSide.none,
        bottom: BorderSide.none,
        left: BorderSide.none,
        right: BorderSide.none,
      ),
      tableColumnWidth: const IntrinsicColumnWidth(),
      tableCellsPadding: const EdgeInsets.symmetric(
        horizontal: 14,
        vertical: 10,
      ),
      tableCellsDecoration: BoxDecoration(
        color: AppColors.sidebarBg.withValues(alpha: 0.85),
      ),
    );

    return MarkdownBody(
      data: data,
      selectable: selectable,
      styleSheet: sheet,
      softLineBreak: true,
      builders: {
        'code': _HighlightCodeBuilder(),
      },
    );
  }
}

class _HighlightCodeBuilder extends MarkdownElementBuilder {
  @override
  Widget? visitElementAfter(md.Element element, TextStyle? preferredStyle) {
    final isBlock = element.attributes['class'] != null ||
        (element.textContent.contains('\n'));

    if (!isBlock) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
        decoration: BoxDecoration(
          color: AppColors.inputFill,
          borderRadius: BorderRadius.circular(4),
        ),
        child: Text(
          element.textContent,
          style: preferredStyle?.copyWith(
                fontFamily: 'monospace',
                fontSize: 13,
              ) ??
              const TextStyle(fontFamily: 'monospace', fontSize: 13),
        ),
      );
    }

    var language = 'plaintext';
    final classAttr = element.attributes['class'];
    if (classAttr != null && classAttr.startsWith('language-')) {
      language = classAttr.substring('language-'.length);
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: ColoredBox(
        color: const Color(0xFFF6F8FA),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              color: const Color(0xFFEEF1F4),
              child: Text(
                language,
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.all(12),
              child: HighlightView(
                element.textContent,
                language: language,
                theme: githubTheme,
                textStyle: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 13,
                  height: 1.45,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
