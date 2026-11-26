import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../voice/widgets/tts_speak_button.dart';
import '../models/chat_message.dart';
import '../models/token_usage.dart';
import '../models/web_search.dart';
import '../providers/chat_provider.dart';
import '../providers/message_search_provider.dart';
import '../providers/settings_provider.dart';
import '../services/message_search.dart';
import '../services/pricing.dart';
import 'branch_navigator.dart';
import 'markdown_content.dart';
import 'summary_bubble.dart';

class MessageBubble extends ConsumerWidget {
  const MessageBubble({
    super.key,
    required this.message,
    this.showRegenerate = false,
    this.branchIndex = 0,
    this.branchTotal = 1,
    this.canFork = false,
  });

  final ChatMessage message;
  final bool showRegenerate;
  final int branchIndex;
  final int branchTotal;
  final bool canFork;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (message.isSummary) {
      return SummaryBubble(message: message);
    }
    if (message.isUser) {
      return _UserBubble(
        message: message,
        branchIndex: branchIndex,
        branchTotal: branchTotal,
        canFork: canFork,
      );
    }
    return _AssistantBubble(
      message: message,
      showRegenerate: showRegenerate,
      branchIndex: branchIndex,
      branchTotal: branchTotal,
      canFork: canFork,
    );
  }
}

class _UserBubble extends ConsumerWidget {
  const _UserBubble({
    required this.message,
    required this.branchIndex,
    required this.branchTotal,
    required this.canFork,
  });

  final ChatMessage message;
  final int branchIndex;
  final int branchTotal;
  final bool canFork;

  Future<void> _edit(BuildContext context, WidgetRef ref) async {
    final controller = TextEditingController(text: message.content);
    final result = await showDialog<String>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('编辑消息'),
          content: TextField(
            controller: controller,
            maxLines: 6,
            minLines: 3,
            autofocus: true,
            decoration: const InputDecoration(
              hintText: '修改后将从此处分支出新对话',
              border: OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.of(context).pop(controller.text.trim()),
              child: const Text('发送'),
            ),
          ],
        );
      },
    );
    controller.dispose();
    if (result == null || result.isEmpty) return;
    if (result == message.content.trim()) return;
    await ref.read(chatProvider.notifier).editUserMessage(message.id, result);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isGenerating = ref.watch(chatProvider.select((s) => s.isGenerating));
    final excluded = message.excludedFromContext;
    final search = ref.watch(messageSearchProvider);
    final colors = AppColors.of(context);
    final activeHit = search.activeHit;
    final isActiveMessage = search.isActiveMessage(message.id);
    final query =
        isActiveMessage ? search.query.trim() : '';
    final activeContentHit = isActiveMessage &&
        activeHit != null &&
        activeHit.field == MessageSearchField.content;

    return LayoutBuilder(
      builder: (context, constraints) {
        return Align(
          alignment: Alignment.centerRight,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: constraints.maxWidth * 0.82),
            child: Opacity(
              opacity: excluded ? 0.55 : 1,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (excluded)
                    const Padding(
                      padding: EdgeInsets.only(top: 6, bottom: 2),
                      child: _ExcludedBadge(alignEnd: true),
                    ),
                  Container(
                    margin: EdgeInsets.only(top: excluded ? 0 : 8),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.12),
                      borderRadius: const BorderRadius.only(
                        topLeft: Radius.circular(16),
                        topRight: Radius.circular(16),
                        bottomLeft: Radius.circular(16),
                        bottomRight: Radius.circular(4),
                      ),
                      border: isActiveMessage
                          ? Border.all(
                              color: colors.searchHighlightActive,
                              width: 2,
                            )
                          : excluded
                              ? Border.all(
                                  color: colors.textSecondary
                                      .withValues(alpha: 0.35),
                                )
                              : null,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        if (message.hasAttachments) ...[
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            alignment: WrapAlignment.end,
                            children: [
                              for (final file in message.attachments)
                                _SentAttachmentChip(
                                  name: file.name,
                                  isImage: file.isImage,
                                ),
                            ],
                          ),
                          if (message.content.isNotEmpty)
                            const SizedBox(height: 8),
                        ],
                        if (message.content.isNotEmpty)
                          Text.rich(
                            query.isEmpty
                                ? TextSpan(
                                    text: message.content,
                                    style: TextStyle(
                                      fontSize: 15,
                                      height: 1.45,
                                      color: colors.textPrimary,
                                      decoration: excluded
                                          ? TextDecoration.lineThrough
                                          : TextDecoration.none,
                                      decorationColor: colors.textSecondary,
                                    ),
                                  )
                                : MessageSearch.highlightSpans(
                                    text: message.content,
                                    query: query,
                                    style: TextStyle(
                                      fontSize: 15,
                                      height: 1.45,
                                      color: colors.textPrimary,
                                      decoration: excluded
                                          ? TextDecoration.lineThrough
                                          : TextDecoration.none,
                                      decorationColor: colors.textSecondary,
                                    ),
                                    highlightColor: colors.searchHighlight,
                                    activeHighlightColor:
                                        colors.searchHighlightActive,
                                    activeStart: activeContentHit
                                        ? activeHit.start
                                        : null,
                                    activeEnd: activeContentHit
                                        ? activeHit.end
                                        : null,
                                  ),
                          ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 2, bottom: 4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (branchTotal > 1)
                          BranchNavigator(
                            index: branchIndex,
                            total: branchTotal,
                            onPrevious: isGenerating || branchIndex <= 0
                                ? null
                                : () => ref
                                    .read(chatProvider.notifier)
                                    .switchBranch(message.id, -1),
                            onNext: isGenerating ||
                                    branchIndex >= branchTotal - 1
                                ? null
                                : () => ref
                                    .read(chatProvider.notifier)
                                    .switchBranch(message.id, 1),
                          ),
                        if (!isGenerating) ...[
                          _ActionIcon(
                            tooltip: '编辑并分支',
                            icon: Icons.edit_outlined,
                            onPressed: () => _edit(context, ref),
                          ),
                          if (canFork)
                            _ActionIcon(
                              tooltip: 'Fork 为新对话',
                              icon: Icons.call_split_rounded,
                              onPressed: () {
                                final id = ref
                                    .read(chatProvider.notifier)
                                    .forkSession(fromMessageId: message.id);
                                if (id == null || !context.mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('已创建分支对话'),
                                    duration: Duration(seconds: 2),
                                  ),
                                );
                              },
                            ),
                          if (!isGenerating &&
                              ref
                                  .read(chatProvider.notifier)
                                  .canCompressUpTo(message.id))
                            _ActionIcon(
                              tooltip: '压缩至此（含本条）',
                              icon: Icons.compress_rounded,
                              onPressed: () => runContextCompress(
                                context,
                                ref,
                                messageId: message.id,
                              ),
                            ),
                          _ActionIcon(
                            tooltip: excluded ? '重新纳入上下文' : '排除出上下文',
                            icon: excluded
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                            onPressed: () => ref
                                .read(chatProvider.notifier)
                                .toggleMessageExcluded(message.id),
                          ),
                          _ActionIcon(
                            tooltip: '删除此消息及后续',
                            icon: Icons.delete_outline,
                            color: const Color(0xFFDC2626),
                            onPressed: () => confirmDeleteMessage(
                              context,
                              ref,
                              messageId: message.id,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _SentAttachmentChip extends StatelessWidget {
  const _SentAttachmentChip({required this.name, required this.isImage});

  final String name;
  final bool isImage;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.of(context).surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.of(context).border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isImage ? Icons.image_outlined : Icons.attach_file,
            size: 14,
            color: AppColors.primary,
          ),
          const SizedBox(width: 4),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 140),
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}

class _AssistantBubble extends ConsumerWidget {
  const _AssistantBubble({
    required this.message,
    required this.showRegenerate,
    required this.branchIndex,
    required this.branchTotal,
    required this.canFork,
  });

  final ChatMessage message;
  final bool showRegenerate;
  final int branchIndex;
  final int branchTotal;
  final bool canFork;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final showCursor = message.isStreaming;
    final isGenerating = ref.watch(chatProvider.select((s) => s.isGenerating));
    final hasReasoning =
        message.reasoningContent != null &&
        message.reasoningContent!.isNotEmpty;
    final activity = message.searchActivity;
    final searching = showCursor && (activity?.inProgress ?? false);
    final isResuming =
        ref.watch(chatProvider.select((s) => s.isResuming));
    final excluded = message.excludedFromContext;
    final search = ref.watch(messageSearchProvider);
    final colors = AppColors.of(context);
    final activeHit = search.activeHit;
    final isActiveMessage = search.isActiveMessage(message.id);
    final query = isActiveMessage ? search.query.trim() : '';
    final forceExpandReasoning = isActiveMessage &&
        activeHit != null &&
        activeHit.field == MessageSearchField.reasoning;
    final contentHighlightActive = isActiveMessage &&
        activeHit != null &&
        activeHit.field == MessageSearchField.content;
    final statusLabel = showCursor
        ? (activity?.label ??
            (isResuming ? '正在从断点续传…' : 'DeepSeek 正在输入…'))
        : 'DeepSeek';

    return Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Opacity(
          opacity: excluded ? 0.55 : 1,
          child: DecoratedBox(
            decoration: isActiveMessage
                ? BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: colors.searchHighlightActive,
                      width: 2,
                    ),
                    color: colors.searchHighlight.withValues(alpha: 0.22),
                  )
                : const BoxDecoration(),
            child: Padding(
              padding: isActiveMessage
                  ? const EdgeInsets.fromLTRB(10, 8, 10, 8)
                  : EdgeInsets.zero,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        searching
                            ? Icons.travel_explore_rounded
                            : Icons.waves,
                        size: 16,
                        color: searching
                            ? AppColors.webSearch
                            : AppColors.primary,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          statusLabel,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: searching
                                ? AppColors.webSearch
                                : colors.textSecondary,
                          ),
                        ),
                      ),
                      if (excluded) const _ExcludedBadge(),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (activity != null &&
                      (showCursor || message.hasSources)) ...[
                    _SearchActivityChip(activity: activity),
                    const SizedBox(height: 10),
                  ],
                  if (hasReasoning) ...[
                    _ReasoningBlock(
                      text: message.reasoningContent!,
                      highlightQuery: query.isEmpty ? null : query,
                      forceExpanded: forceExpandReasoning,
                      activeStart:
                          forceExpandReasoning ? activeHit.start : null,
                      activeEnd: forceExpandReasoning ? activeHit.end : null,
                    ),
                    const SizedBox(height: 10),
                  ],
                  if (message.content.isNotEmpty || showCursor)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Flexible(
                          child: excluded
                              ? DefaultTextStyle.merge(
                                  style: TextStyle(
                                    decoration: TextDecoration.lineThrough,
                                    decorationColor: colors.textSecondary,
                                  ),
                                  child: MarkdownContent(
                                    data: message.content,
                                    highlightQuery:
                                        query.isEmpty ? null : query,
                                    highlightActive: contentHighlightActive,
                                  ),
                                )
                              : MarkdownContent(
                                  data: message.content,
                                  highlightQuery:
                                      query.isEmpty ? null : query,
                                  highlightActive: contentHighlightActive,
                                ),
                        ),
                        if (showCursor) const _TypingCaret(),
                      ],
                    )
                  else if (!message.hasError)
                    Text(
                      '…',
                      style: TextStyle(color: colors.textSecondary),
                    ),
                  if (message.hasSources) ...[
                    const SizedBox(height: 12),
                    _SourcesBlock(sources: message.sources),
                  ],
                  if (message.hasError) ...[
                    const SizedBox(height: 10),
                    _ErrorRetryBanner(
                      message: message.errorMessage ?? '生成失败',
                      onRetry: () => ref
                          .read(chatProvider.notifier)
                          .regenerateAssistant(message.id),
                    ),
                  ],
                  if (!showCursor &&
                      message.usage != null &&
                      ref.watch(
                        settingsProvider.select((s) => s.showCostEstimate),
                      )) ...[
                    const SizedBox(height: 8),
                    _UsageFooter(usage: message.usage!),
                  ],
                  if (!showCursor && !message.hasError) ...[
                    const SizedBox(height: 6),
                    _AssistantActions(
                      messageId: message.id,
                      text: message.content,
                      showRegenerate: showRegenerate && !isGenerating,
                      branchIndex: branchIndex,
                      branchTotal: branchTotal,
                      canFork: canFork && !isGenerating,
                      excluded: excluded,
                      canMutateContext: !isGenerating,
                      onRegenerate: () => ref
                          .read(chatProvider.notifier)
                          .regenerateAssistant(message.id),
                      onPreviousBranch: isGenerating || branchIndex <= 0
                          ? null
                          : () => ref
                              .read(chatProvider.notifier)
                              .switchBranch(message.id, -1),
                      onNextBranch: isGenerating ||
                              branchIndex >= branchTotal - 1
                          ? null
                          : () => ref
                              .read(chatProvider.notifier)
                              .switchBranch(message.id, 1),
                      onFork: () {
                        final id = ref
                            .read(chatProvider.notifier)
                            .forkSession(fromMessageId: message.id);
                        if (id == null || !context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('已创建分支对话'),
                            duration: Duration(seconds: 2),
                          ),
                        );
                      },
                      onToggleExclude: () => ref
                          .read(chatProvider.notifier)
                          .toggleMessageExcluded(message.id),
                      onDelete: () => confirmDeleteMessage(
                        context,
                        ref,
                        messageId: message.id,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AssistantActions extends StatelessWidget {
  const _AssistantActions({
    required this.messageId,
    required this.text,
    required this.showRegenerate,
    required this.branchIndex,
    required this.branchTotal,
    required this.canFork,
    required this.excluded,
    required this.canMutateContext,
    required this.onRegenerate,
    required this.onPreviousBranch,
    required this.onNextBranch,
    required this.onFork,
    required this.onToggleExclude,
    required this.onDelete,
  });

  final String messageId;
  final String text;
  final bool showRegenerate;
  final int branchIndex;
  final int branchTotal;
  final bool canFork;
  final bool excluded;
  final bool canMutateContext;
  final VoidCallback onRegenerate;
  final VoidCallback? onPreviousBranch;
  final VoidCallback? onNextBranch;
  final VoidCallback onFork;
  final VoidCallback onToggleExclude;
  final VoidCallback onDelete;

  Future<void> _copy(BuildContext context) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已复制到剪贴板'), duration: Duration(seconds: 1)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (branchTotal > 1)
          BranchNavigator(
            index: branchIndex,
            total: branchTotal,
            onPrevious: onPreviousBranch,
            onNext: onNextBranch,
          ),
        if (text.trim().isNotEmpty) ...[
          _ActionIcon(
            tooltip: '复制',
            icon: Icons.copy_outlined,
            onPressed: () => _copy(context),
          ),
          TtsSpeakButton(messageId: messageId, text: text),
        ],
        if (showRegenerate)
          _ActionIcon(
            tooltip: '重新生成（新分支）',
            icon: Icons.refresh_rounded,
            onPressed: onRegenerate,
          ),
        if (canFork)
          _ActionIcon(
            tooltip: 'Fork 为新对话',
            icon: Icons.call_split_rounded,
            onPressed: onFork,
          ),
        if (canMutateContext) ...[
          _ActionIcon(
            tooltip: excluded ? '重新纳入上下文' : '排除出上下文',
            icon: excluded
                ? Icons.visibility_outlined
                : Icons.visibility_off_outlined,
            onPressed: onToggleExclude,
          ),
          _ActionIcon(
            tooltip: '删除此消息及后续',
            icon: Icons.delete_outline,
            color: const Color(0xFFDC2626),
            onPressed: onDelete,
          ),
        ],
      ],
    );
  }
}

class _ExcludedBadge extends StatelessWidget {
  const _ExcludedBadge({this.alignEnd = false});

  final bool alignEnd;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: alignEnd ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: AppColors.of(context).hover,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: AppColors.of(context).border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.visibility_off_outlined,
              size: 12,
              color: AppColors.of(context).textSecondary,
            ),
            SizedBox(width: 4),
            Text(
              '已排除出上下文',
              style: TextStyle(
                fontSize: 11,
                color: AppColors.of(context).textSecondary,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> confirmDeleteMessage(
  BuildContext context,
  WidgetRef ref, {
  required String messageId,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) {
      return AlertDialog(
        title: const Text('删除消息？'),
        content: const Text(
          '将删除这条消息及其后续回复（含子分支）。此操作不可撤销。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
            ),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('删除'),
          ),
        ],
      );
    },
  );
  if (confirmed != true || !context.mounted) return;
  ref.read(chatProvider.notifier).deleteMessage(messageId);
}

class _ActionIcon extends StatelessWidget {
  const _ActionIcon({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    this.color,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      visualDensity: VisualDensity.compact,
      onPressed: onPressed,
      icon: Icon(icon, size: 18, color: color ?? AppColors.of(context).textSecondary),
    );
  }
}

class _SearchActivityChip extends StatelessWidget {
  const _SearchActivityChip({required this.activity});

  final SearchActivity activity;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.webSearch.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: AppColors.webSearch.withValues(alpha: 0.28),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            if (activity.inProgress)
              const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: AppColors.webSearch,
                ),
              )
            else
              const Icon(
                Icons.check_circle_outline,
                size: 16,
                color: AppColors.webSearch,
              ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                activity.label,
                style: const TextStyle(
                  fontSize: 12.5,
                  height: 1.35,
                  fontWeight: FontWeight.w500,
                  color: AppColors.webSearch,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SourcesBlock extends StatefulWidget {
  const _SourcesBlock({required this.sources});

  final List<WebSource> sources;

  @override
  State<_SourcesBlock> createState() => _SourcesBlockState();
}

class _SourcesBlockState extends State<_SourcesBlock> {
  bool _expanded = false;

  Future<void> _copyUrl(BuildContext context, WebSource source) async {
    await Clipboard.setData(ClipboardData(text: source.url));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('已复制链接：${source.displayTitle}'),
        duration: const Duration(seconds: 1),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sources = widget.sources;
    if (sources.isEmpty) return const SizedBox.shrink();

    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.of(context).sidebarBg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.of(context).border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(10)),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: [
                  const Icon(
                    Icons.link_rounded,
                    size: 16,
                    color: AppColors.webSearch,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '参考来源 · ${sources.length}',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.webSearch,
                      ),
                    ),
                  ),
                  Icon(
                    _expanded ? Icons.expand_less : Icons.expand_more,
                    size: 18,
                    color: AppColors.of(context).textSecondary,
                  ),
                ],
              ),
            ),
          ),
          if (_expanded)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
              child: Column(
                children: [
                  for (var i = 0; i < sources.length; i++) ...[
                    if (i > 0) const SizedBox(height: 4),
                    Material(
                      color: Colors.transparent,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => _copyUrl(context, sources[i]),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 8,
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                width: 20,
                                height: 20,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: AppColors.webSearch
                                      .withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  '${i + 1}',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.webSearch,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      sources[i].displayTitle,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 13,
                                        height: 1.35,
                                        fontWeight: FontWeight.w600,
                                        color: AppColors.of(context).textPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      sources[i].siteName?.trim().isNotEmpty ==
                                              true
                                          ? sources[i].siteName!
                                          : (Uri.tryParse(sources[i].url)
                                                  ?.host ??
                                              sources[i].url),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: AppColors.of(context).textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Icon(
                                Icons.copy_outlined,
                                size: 14,
                                color: AppColors.of(context).textSecondary,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _ReasoningBlock extends StatefulWidget {
  const _ReasoningBlock({
    required this.text,
    this.highlightQuery,
    this.forceExpanded = false,
    this.activeStart,
    this.activeEnd,
  });

  final String text;
  final String? highlightQuery;
  final bool forceExpanded;
  final int? activeStart;
  final int? activeEnd;

  @override
  State<_ReasoningBlock> createState() => _ReasoningBlockState();
}

class _ReasoningBlockState extends State<_ReasoningBlock> {
  bool _expanded = false;

  @override
  void initState() {
    super.initState();
    _expanded = widget.forceExpanded;
  }

  @override
  void didUpdateWidget(covariant _ReasoningBlock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.forceExpanded && !oldWidget.forceExpanded) {
      _expanded = true;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final query = widget.highlightQuery?.trim() ?? '';
    final bodyStyle = TextStyle(
      fontSize: 13,
      height: 1.5,
      color: colors.textSecondary,
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.sidebarBg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(10)),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: [
                  const Icon(
                    Icons.psychology_alt_outlined,
                    size: 16,
                    color: AppColors.deepThink,
                  ),
                  const SizedBox(width: 6),
                  const Expanded(
                    child: Text(
                      '深度思考',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.deepThink,
                      ),
                    ),
                  ),
                  Icon(
                    _expanded ? Icons.expand_less : Icons.expand_more,
                    size: 18,
                    color: colors.textSecondary,
                  ),
                ],
              ),
            ),
          ),
          if (_expanded)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Text.rich(
                query.isEmpty
                    ? TextSpan(text: widget.text, style: bodyStyle)
                    : MessageSearch.highlightSpans(
                        text: widget.text,
                        query: query,
                        style: bodyStyle,
                        highlightColor: colors.searchHighlight,
                        activeHighlightColor: colors.searchHighlightActive,
                        activeStart: widget.activeStart,
                        activeEnd: widget.activeEnd,
                      ),
              ),
            ),
        ],
      ),
    );
  }
}

class _TypingCaret extends StatefulWidget {
  const _TypingCaret();

  @override
  State<_TypingCaret> createState() => _TypingCaretState();
}

class _TypingCaretState extends State<_TypingCaret>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _controller,
      child: Container(
        width: 8,
        height: 16,
        margin: const EdgeInsets.only(left: 2, bottom: 2),
        decoration: BoxDecoration(
          color: AppColors.primary,
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
  }
}


class _UsageFooter extends StatelessWidget {
  const _UsageFooter({required this.usage});

  final TokenUsage usage;

  @override
  Widget build(BuildContext context) {
    final cost = usage.estimatedCostUsd;
    final costLabel = cost == null
        ? null
        : '${DeepSeekPricing.formatCny(cost)} · ${DeepSeekPricing.formatUsd(cost)}';
    final parts = <String>[
      '本次 ${usage.promptTokens}+${usage.completionTokens} tokens',
      if (usage.promptCacheHitTokens > 0)
        '缓存命中 ${usage.promptCacheHitTokens}',
      if (costLabel != null) costLabel,
    ];
    return Text(
      parts.join(' · '),
      style: TextStyle(
        fontSize: 11.5,
        color: AppColors.of(context).textSecondary,
        height: 1.3,
      ),
    );
  }
}

class _ErrorRetryBanner extends StatelessWidget {
  const _ErrorRetryBanner({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.of(context).errorFill,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.of(context).errorBorder),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.error_outline, size: 18, color: Color(0xFFCF1322)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                fontSize: 13,
                height: 1.4,
                color: AppColors.of(context).isDark
                    ? const Color(0xFFFFA39E)
                    : const Color(0xFFA8071A),
              ),
            ),
          ),
          TextButton(
            onPressed: onRetry,
            style: TextButton.styleFrom(
              foregroundColor: AppColors.primary,
              visualDensity: VisualDensity.compact,
            ),
            child: const Text('重试'),
          ),
        ],
      ),
    );
  }
}
