import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_highlight/themes/atom-one-dark.dart';
import 'package:flutter_highlight/themes/github.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:highlight/highlight.dart' show Node, highlight;
import 'package:markdown/markdown.dart' as md;

import '../../../core/theme/app_theme.dart';

/// Renders assistant Markdown with fenced-code highlighting
/// and per-block copy actions for code / tables.
class MarkdownContent extends StatelessWidget {
  const MarkdownContent({
    super.key,
    required this.data,
    /// Prefer false under a parent [SelectionArea] so multi-block drag-select works.
    this.selectable = false,
    this.highlightQuery,
    this.highlightActive = false,
  });

  final String data;
  final bool selectable;

  /// When set, keyword occurrences are painted with a find highlight.
  final String? highlightQuery;

  /// Stronger highlight while this block owns the current find hit.
  final bool highlightActive;

  static final List<md.BlockSyntax> _blockSyntaxes = <md.BlockSyntax>[
    const md.FencedCodeBlockSyntax(),
    const _CopyableTableSyntax(),
    const md.UnorderedListWithCheckboxSyntax(),
    const md.OrderedListWithCheckboxSyntax(),
    const md.FootnoteDefSyntax(),
  ];

  static final md.ExtensionSet _extensionSet = md.ExtensionSet(
    _blockSyntaxes,
    md.ExtensionSet.gitHubFlavored.inlineSyntaxes,
  );

  @override
  Widget build(BuildContext context) {
    if (data.trim().isEmpty) {
      return const SizedBox.shrink();
    }

    final colors = AppColors.of(context);
    final needle = highlightQuery?.trim() ?? '';
    final extensionSet = needle.isEmpty
        ? _extensionSet
        : md.ExtensionSet(
            _blockSyntaxes,
            <md.InlineSyntax>[
              _SearchHighlightSyntax(needle),
              ...md.ExtensionSet.gitHubFlavored.inlineSyntaxes,
            ],
          );

    final sheet = MarkdownStyleSheet.fromTheme(Theme.of(context)).copyWith(
      p: TextStyle(
        fontSize: 15,
        height: 1.55,
        color: AppColors.of(context).textPrimary,
      ),
      h1: TextStyle(
        fontSize: 22,
        height: 1.3,
        fontWeight: FontWeight.w700,
        color: AppColors.of(context).textPrimary,
      ),
      h2: TextStyle(
        fontSize: 18,
        height: 1.35,
        fontWeight: FontWeight.w700,
        color: AppColors.of(context).textPrimary,
      ),
      h3: TextStyle(
        fontSize: 16,
        height: 1.4,
        fontWeight: FontWeight.w600,
        color: AppColors.of(context).textPrimary,
      ),
      h1Padding: const EdgeInsets.only(top: 18, bottom: 8),
      h2Padding: const EdgeInsets.only(top: 16, bottom: 6),
      h3Padding: const EdgeInsets.only(top: 14, bottom: 6),
      pPadding: const EdgeInsets.only(bottom: 8),
      listBullet: TextStyle(
        fontSize: 15,
        height: 1.45,
        color: AppColors.of(context).textPrimary,
      ),
      listIndent: 22,
      orderedListAlign: WrapAlignment.start,
      unorderedListAlign: WrapAlignment.start,
      code: TextStyle(
        fontFamily: 'monospace',
        fontSize: 13,
        backgroundColor: AppColors.of(context).inputFill,
        color: AppColors.of(context).textPrimary,
      ),
      blockquoteDecoration: BoxDecoration(
        color: AppColors.of(context).inputFill,
        borderRadius: const BorderRadius.only(
          topRight: Radius.circular(8),
          bottomRight: Radius.circular(8),
        ),
        border: const Border(
          left: BorderSide(color: AppColors.primary, width: 3),
        ),
      ),
      blockquotePadding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      horizontalRuleDecoration: BoxDecoration(
        border: Border(top: BorderSide(color: AppColors.of(context).border, width: 1)),
      ),
      tableHead: TextStyle(
        fontSize: 13.5,
        fontWeight: FontWeight.w600,
        color: AppColors.of(context).textPrimary,
      ),
      tableBody: TextStyle(
        fontSize: 13.5,
        height: 1.4,
        color: AppColors.of(context).textPrimary,
      ),
      tableHeadAlign: TextAlign.left,
      tableBorder: TableBorder(
        horizontalInside: BorderSide(
          color: AppColors.of(context).border.withValues(alpha: 0.7),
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
        color: AppColors.of(context).sidebarBg.withValues(alpha: 0.85),
      ),
    );

    return MarkdownBody(
      data: data,
      selectable: selectable,
      styleSheet: sheet,
      softLineBreak: true,
      extensionSet: extensionSet,
      builders: {
        'code': _HighlightCodeBuilder(),
        'md_table': _CopyableTableBuilder(),
        if (needle.isNotEmpty)
          'search_hl': _SearchHighlightBuilder(
            color: highlightActive
                ? colors.searchHighlightActive
                : colors.searchHighlight,
          ),
      },
    );
  }
}

/// Case-insensitive keyword match for in-message find.
class _SearchHighlightSyntax extends md.InlineSyntax {
  _SearchHighlightSyntax(String query)
      : super('(?i)(?:${RegExp.escape(query)})');

  @override
  bool onMatch(md.InlineParser parser, Match match) {
    parser.addNode(md.Element.text('search_hl', match[0]!));
    return true;
  }
}

class _SearchHighlightBuilder extends MarkdownElementBuilder {
  _SearchHighlightBuilder({required this.color});

  final Color color;

  @override
  Widget? visitElementAfter(md.Element element, TextStyle? preferredStyle) {
    return Text(
      element.textContent,
      style: (preferredStyle ?? const TextStyle()).copyWith(
        backgroundColor: color,
        fontWeight: FontWeight.w600,
      ),
    );
  }
}

Future<void> _copyText(BuildContext context, String text) async {
  final trimmed = text.trimRight();
  if (trimmed.isEmpty) return;
  await Clipboard.setData(ClipboardData(text: trimmed));
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(
      content: Text('已复制到剪贴板'),
      duration: Duration(seconds: 1),
    ),
  );
}

class _BlockCopyButton extends StatefulWidget {
  const _BlockCopyButton({required this.text, this.tooltip = '复制'});

  final String text;
  final String tooltip;

  @override
  State<_BlockCopyButton> createState() => _BlockCopyButtonState();
}

class _BlockCopyButtonState extends State<_BlockCopyButton> {
  bool _copied = false;

  Future<void> _onCopy() async {
    await _copyText(context, widget.text);
    if (!mounted) return;
    setState(() => _copied = true);
    await Future<void>.delayed(const Duration(seconds: 1));
    if (mounted) setState(() => _copied = false);
  }

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: _copied ? '已复制' : widget.tooltip,
      visualDensity: VisualDensity.compact,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 32, minHeight: 28),
      onPressed: widget.text.trim().isEmpty ? null : _onCopy,
      icon: Icon(
        _copied ? Icons.check_rounded : Icons.copy_outlined,
        size: 16,
        color: _copied ? AppColors.webSearch : AppColors.of(context).textSecondary,
      ),
    );
  }
}

class _HighlightCodeBuilder extends MarkdownElementBuilder {
  @override
  Widget? visitElementAfter(md.Element element, TextStyle? preferredStyle) {
    final isBlock =
        element.attributes['class'] != null ||
        (element.textContent.contains('\n'));

    if (!isBlock) {
      return Builder(
        builder: (context) {
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
            decoration: BoxDecoration(
              color: AppColors.of(context).inputFill,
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
        },
      );
    }

    var language = 'plaintext';
    final classAttr = element.attributes['class'];
    if (classAttr != null && classAttr.startsWith('language-')) {
      language = classAttr.substring('language-'.length);
    }

    final code = element.textContent;

    // Plain Text.rich so parent SelectionArea can include code in multi-line
    // drags; header button still copies the whole fence in one tap.
    return Builder(
      builder: (context) {
        final colors = AppColors.of(context);
        return ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: ColoredBox(
            color: colors.codeBlockBg,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Keep chrome out of transcript selection.
                SelectionContainer.disabled(
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(12, 2, 4, 2),
                    color: colors.codeBlockHeader,
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            language,
                            style: TextStyle(
                              fontSize: 12,
                              color: colors.textSecondary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        _BlockCopyButton(text: code, tooltip: '复制代码'),
                      ],
                    ),
                  ),
                ),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.all(12),
                  child: _HighlightCode(
                    code: code,
                    language: language,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Syntax-highlighted code as [Text.rich] (participates in [SelectionArea]).
class _HighlightCode extends StatelessWidget {
  const _HighlightCode({
    required this.code,
    required this.language,
  });

  final String code;
  final String language;

  static const _rootKey = 'root';
  static const _textStyle = TextStyle(
    fontFamily: 'monospace',
    fontSize: 13,
    height: 1.45,
  );

  static List<TextSpan> _convert(
    List<Node> nodes,
    Map<String, TextStyle> theme,
  ) {
    final spans = <TextSpan>[];
    var current = spans;
    final stack = <List<TextSpan>>[];

    void traverse(Node node) {
      if (node.value != null) {
        current.add(
          node.className == null
              ? TextSpan(text: node.value)
              : TextSpan(text: node.value, style: theme[node.className!]),
        );
        return;
      }
      if (node.children == null) return;
      final nested = <TextSpan>[];
      current.add(TextSpan(children: nested, style: theme[node.className!]));
      stack.add(current);
      current = nested;
      for (final child in node.children!) {
        traverse(child);
      }
      current = stack.isEmpty ? spans : stack.removeLast();
    }

    for (final node in nodes) {
      traverse(node);
    }
    return spans;
  }

  @override
  Widget build(BuildContext context) {
    final theme = AppColors.of(context).isDark ? atomOneDarkTheme : githubTheme;
    final nodes = highlight.parse(code, language: language).nodes ?? const [];
    final base = _textStyle.copyWith(
      color: theme[_rootKey]?.color ??
          (AppColors.of(context).isDark ? const Color(0xFFABB2BF) : const Color(0xff000000)),
    );

    return Text.rich(
      TextSpan(
        style: base,
        children: _convert(nodes, theme),
      ),
    );
  }
}

/// Replaces GFM [TableSyntax] so tables render as a custom block we can wrap
/// with an independent copy control (flutter_markdown ignores `table` builders).
class _CopyableTableSyntax extends md.BlockSyntax {
  const _CopyableTableSyntax();

  static const _inner = md.TableSyntax();

  @override
  bool canEndBlock(md.BlockParser parser) => true;

  @override
  RegExp get pattern => _inner.pattern;

  @override
  bool canParse(md.BlockParser parser) => _inner.canParse(parser);

  @override
  md.Node? parse(md.BlockParser parser) {
    final node = _inner.parse(parser);
    if (node is! md.Element || node.tag != 'table') return node;

    final rows = _extractRows(node);
    final element = md.Element.empty('md_table');
    element.attributes['data'] = jsonEncode(rows);
    return element;
  }

  static List<List<String>> _extractRows(md.Element table) {
    final rows = <List<String>>[];
    for (final section in table.children ?? const <md.Node>[]) {
      if (section is! md.Element) continue;
      for (final row in section.children ?? const <md.Node>[]) {
        if (row is! md.Element || row.tag != 'tr') continue;
        rows.add([
          for (final cell in row.children ?? const <md.Node>[])
            if (cell is md.Element) cell.textContent.trim(),
        ]);
      }
    }
    return rows;
  }
}

class _CopyableTableBuilder extends MarkdownElementBuilder {
  @override
  bool isBlockElement() => true;

  @override
  Widget? visitElementAfterWithContext(
    BuildContext context,
    md.Element element,
    TextStyle? preferredStyle,
    TextStyle? parentStyle,
  ) {
    final raw = element.attributes['data'];
    if (raw == null || raw.isEmpty) return const SizedBox.shrink();

    List<List<String>> rows;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const SizedBox.shrink();
      rows = [
        for (final row in decoded)
          if (row is List)
            [for (final cell in row) '$cell']
          else
            <String>[],
      ];
    } catch (_) {
      return const SizedBox.shrink();
    }

    if (rows.isEmpty) return const SizedBox.shrink();

    final copyText = _toMarkdownTable(rows);

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: ColoredBox(
          color: AppColors.of(context).sidebarBg.withValues(alpha: 0.85),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SelectionContainer.disabled(
                child: Container(
                  padding: const EdgeInsets.fromLTRB(12, 2, 4, 2),
                  color: AppColors.of(context).codeBlockHeader,
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '表格',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.of(context).textSecondary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      _BlockCopyButton(text: copyText, tooltip: '复制表格'),
                    ],
                  ),
                ),
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Table(
                  defaultColumnWidth: const IntrinsicColumnWidth(),
                  defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                  border: TableBorder(
                    horizontalInside: BorderSide(
                      color: AppColors.of(context).border.withValues(alpha: 0.7),
                      width: 1,
                    ),
                  ),
                  children: [
                    for (var i = 0; i < rows.length; i++)
                      TableRow(
                        decoration: i == 0
                            ? null
                            : (i.isOdd
                                  ? null
                                  : BoxDecoration(
                                      color: AppColors.of(context).sidebarBg.withValues(
                                        alpha: 0.85,
                                      ),
                                    )),
                        children: [
                          for (final cell in rows[i])
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              child: Text(
                                cell,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  height: 1.4,
                                  fontWeight: i == 0
                                      ? FontWeight.w600
                                      : FontWeight.w400,
                                  color: AppColors.of(context).textPrimary,
                                ),
                              ),
                            ),
                        ],
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _toMarkdownTable(List<List<String>> rows) {
    if (rows.isEmpty) return '';
    final colCount = rows.map((r) => r.length).fold<int>(0, (a, b) => a > b ? a : b);
    if (colCount == 0) return '';

    String cell(List<String> row, int i) {
      final text = i < row.length ? row[i] : '';
      return text.replaceAll('|', '\\|');
    }

    String line(List<String> row) =>
        '| ${List.generate(colCount, (i) => cell(row, i)).join(' | ')} |';

    final buffer = StringBuffer()
      ..writeln(line(rows.first))
      ..writeln('| ${List.filled(colCount, '---').join(' | ')} |');
    for (final row in rows.skip(1)) {
      buffer.writeln(line(row));
    }
    return buffer.toString().trimRight();
  }
}
