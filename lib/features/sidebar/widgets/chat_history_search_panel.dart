import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../chat/providers/message_search_provider.dart';
import '../../chat/services/message_search.dart';

/// ChatGPT / DeepSeek / 元宝 style: search all history in the sidebar.
class ChatHistorySearchPanel extends ConsumerStatefulWidget {
  const ChatHistorySearchPanel({
    super.key,
    this.onResultSelected,
  });

  /// e.g. close the mobile drawer after picking a hit.
  final VoidCallback? onResultSelected;

  @override
  ConsumerState<ChatHistorySearchPanel> createState() =>
      _ChatHistorySearchPanelState();
}

class _ChatHistorySearchPanelState
    extends ConsumerState<ChatHistorySearchPanel> {
  late final TextEditingController _controller;
  late final FocusNode _focusNode;

  @override
  void initState() {
    super.initState();
    final initial = ref.read(messageSearchProvider).query;
    _controller = TextEditingController(text: initial);
    _focusNode = FocusNode();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      ref.read(messageSearchProvider.notifier).close();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  String _fieldLabel(MessageSearchField field) {
    return switch (field) {
      MessageSearchField.title => '标题',
      MessageSearchField.content => '消息',
      MessageSearchField.reasoning => '思考',
    };
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final search = ref.watch(messageSearchProvider);
    final query = search.query.trim();
    final hits = search.hits;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
          child: Row(
            children: [
              IconButton(
                tooltip: '返回',
                onPressed: () =>
                    ref.read(messageSearchProvider.notifier).close(),
                icon: const Icon(Icons.arrow_back, size: 20),
                visualDensity: VisualDensity.compact,
              ),
              Expanded(
                child: Text(
                  '搜索聊天',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
          child: Focus(
            onKeyEvent: _onKey,
            child: TextField(
              controller: _controller,
              focusNode: _focusNode,
              textInputAction: TextInputAction.search,
              onChanged: (value) =>
                  ref.read(messageSearchProvider.notifier).setQuery(value),
              decoration: InputDecoration(
                isDense: true,
                hintText: '搜索标题或消息内容…',
                prefixIcon: const Icon(Icons.search, size: 20),
                prefixIconConstraints: const BoxConstraints(
                  minWidth: 36,
                  minHeight: 36,
                ),
                suffixIcon: query.isEmpty
                    ? null
                    : IconButton(
                        tooltip: '清除',
                        onPressed: () {
                          _controller.clear();
                          ref
                              .read(messageSearchProvider.notifier)
                              .setQuery('');
                          _focusNode.requestFocus();
                        },
                        icon: const Icon(Icons.close, size: 18),
                      ),
                filled: true,
                fillColor: colors.inputFill,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 10,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide.none,
                ),
              ),
              style: TextStyle(fontSize: 14, color: colors.textPrimary),
            ),
          ),
        ),
        Expanded(
          child: query.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      '输入关键词，在全部历史中查找对话',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        color: colors.textSecondary,
                      ),
                    ),
                  ),
                )
              : hits.isEmpty
                  ? Center(
                      child: Text(
                        '未找到相关聊天',
                        style: TextStyle(
                          fontSize: 13,
                          color: colors.textSecondary,
                        ),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
                      itemCount: hits.length,
                      itemBuilder: (context, index) {
                        final hit = hits[index];
                        final selected = search.activeIndex == index;
                        return _SearchResultTile(
                          hit: hit,
                          query: query,
                          fieldLabel: _fieldLabel(hit.field),
                          selected: selected,
                          onTap: () {
                            ref
                                .read(messageSearchProvider.notifier)
                                .selectHit(index);
                            widget.onResultSelected?.call();
                          },
                        );
                      },
                    ),
        ),
      ],
    );
  }
}

class _SearchResultTile extends StatelessWidget {
  const _SearchResultTile({
    required this.hit,
    required this.query,
    required this.fieldLabel,
    required this.selected,
    required this.onTap,
  });

  final MessageSearchHit hit;
  final String query;
  final String fieldLabel;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: selected
            ? AppColors.primary.withValues(alpha: 0.10)
            : colors.surface,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        hit.sessionTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      fieldLabel,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text.rich(
                  MessageSearch.highlightSpans(
                    text: hit.snippet,
                    query: query,
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.35,
                      color: colors.textSecondary,
                    ),
                    highlightColor: colors.searchHighlight,
                    activeHighlightColor: colors.searchHighlightActive,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
