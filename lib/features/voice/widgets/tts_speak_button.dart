import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../providers/tts_provider.dart';

/// Speak / stop control under an assistant message (supports barge-in).
class TtsSpeakButton extends ConsumerWidget {
  const TtsSpeakButton({
    super.key,
    required this.messageId,
    required this.text,
  });

  final String messageId;
  final String text;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tts = ref.watch(ttsProvider);
    final active = tts.isActive(messageId);
    final loading = tts.isLoading(messageId);

    return IconButton(
      tooltip: active ? '停止朗读' : '朗读',
      visualDensity: VisualDensity.compact,
      onPressed: text.trim().isEmpty
          ? null
          : () async {
              await ref.read(ttsProvider.notifier).toggle(messageId, text);
              final err = ref.read(ttsProvider).errorMessage;
              if (err != null && context.mounted) {
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(SnackBar(content: Text(err)));
              }
            },
      icon: loading
          ? const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Icon(
              active ? Icons.stop_circle_outlined : Icons.volume_up_outlined,
              size: 18,
              color: active ? AppColors.primary : AppColors.of(context).textSecondary,
            ),
    );
  }
}
