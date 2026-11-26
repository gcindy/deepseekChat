import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../models/chat_message.dart';
import '../models/message_tree.dart';
import '../providers/chat_provider.dart';
import '../providers/message_search_provider.dart';
import '../services/message_search.dart';
import 'markdown_content.dart';

Future<void> runContextCompress(
  BuildContext context,
  WidgetRef ref, {
  required String messageId,
}) async {
  final result = await ref.read(chatProvider.notifier).compressUpTo(messageId);
  if (!context.mounted || result == null) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(result), duration: const Duration(seconds: 3)),
  );
}

class SummaryBubble extends ConsumerWidget {
  const SummaryBubble({super.key, required this.message});

  final ChatMessage message;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isCompressing =
        ref.watch(chatProvider.select((s) => s.isCompressing));
    final isGenerating =
        ref.watch(chatProvider.select((s) => s.isGenerating));
    final allMessages = ref.watch(
      chatProvider.select((s) => s.activeSession?.messages ?? const []),
    );
    final search = ref.watch(messageSearchProvider);
    final colors = AppColors.of(context);
    final isActiveMessage = search.isActiveMessage(message.id);
    final query = isActiveMessage ? search.query.trim() : '';
    final contentHighlightActive = isActiveMessage &&
        search.activeHit?.field == MessageSearchField.content;
    final covered = MessageTree.coveredMessages(allMessages, message);
    final beforeTokens = MessageTree.estimateTokens(covered);
    final afterTokens = MessageTree.estimateTokens([message]);
    final busy = isCompressing || isGenerating;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.summaryTint,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isActiveMessage
                ? colors.searchHighlightActive
                : AppColors.primary.withValues(alpha: 0.22),
            width: isActiveMessage ? 2 : 1,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.compress_rounded, size: 16, color: AppColors.primary),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '已压缩 ${covered.length} 条 · 约 $beforeTokens→$afterTokens tokens',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                  if (isCompressing)
                    const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              MarkdownContent(
                data: message.content,
                highlightQuery: query.isEmpty ? null : query,
                highlightActive: contentHighlightActive,
              ),
              const SizedBox(height: 4),
              Wrap(
                children: [
                  IconButton(
                    tooltip: message.summaryExpanded ? '收起原文' : '展开原文',
                    visualDensity: VisualDensity.compact,
                    icon: Icon(
                      message.summaryExpanded
                          ? Icons.unfold_less_rounded
                          : Icons.unfold_more_rounded,
                      size: 18,
                      color: AppColors.of(context).textSecondary,
                    ),
                    onPressed: () => ref
                        .read(chatProvider.notifier)
                        .toggleSummaryExpanded(message.id),
                  ),
                  if (!busy) ...[
                    IconButton(
                      tooltip: '重新生成摘要',
                      visualDensity: VisualDensity.compact,
                      icon: Icon(
                        Icons.refresh_rounded,
                        size: 18,
                        color: AppColors.of(context).textSecondary,
                      ),
                      onPressed: () async {
                        final result = await ref
                            .read(chatProvider.notifier)
                            .regenerateSummary(message.id);
                        if (!context.mounted || result == null) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(result), duration: const Duration(seconds: 2)),
                        );
                      },
                    ),
                    IconButton(
                      tooltip: '解除压缩',
                      visualDensity: VisualDensity.compact,
                      icon: Icon(
                        Icons.expand_rounded,
                        size: 18,
                        color: AppColors.of(context).textSecondary,
                      ),
                      onPressed: () => ref
                          .read(chatProvider.notifier)
                          .decompressSummary(message.id),
                    ),
                  ],
                ],
              ),
              if (message.summaryExpanded && covered.isNotEmpty) ...[
                const Divider(height: 20),
                Text(
                  '原文（只读，不送入模型）',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.of(context).textSecondary.withValues(alpha: 0.9),
                  ),
                ),
                const SizedBox(height: 8),
                for (final original in covered)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: _CoveredPreview(message: original),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _CoveredPreview extends StatelessWidget {
  const _CoveredPreview({required this.message});

  final ChatMessage message;

  @override
  Widget build(BuildContext context) {
    final label = message.isUser
        ? '用户'
        : (message.isAssistant ? '助手' : '系统');
    final text = message.content.trim().isEmpty
        ? (message.hasAttachments
            ? '[附件: ${message.attachments.map((a) => a.name).join(', ')}]'
            : '（空）')
        : message.content.trim();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.of(context).summaryPreviewFill,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.of(context).border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: AppColors.of(context).textSecondary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            text,
            maxLines: 6,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              height: 1.4,
              color: AppColors.of(context).textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}
