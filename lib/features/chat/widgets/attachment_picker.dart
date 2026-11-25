import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../models/chat_attachment.dart';
import '../providers/attachment_provider.dart';

/// "+" menu: photo / camera / documents.
class AttachmentPicker {
  const AttachmentPicker._();

  static Future<void> show(BuildContext context, WidgetRef ref) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: AppColors.of(context).surface,
      builder: (context) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.photo_library_outlined),
                title: const Text('从相册选择图片'),
                onTap: () async {
                  Navigator.pop(context);
                  await ref.read(attachmentProvider.notifier).pickFromGallery();
                },
              ),
              ListTile(
                leading: const Icon(Icons.photo_camera_outlined),
                title: const Text('拍照'),
                onTap: () async {
                  Navigator.pop(context);
                  await ref.read(attachmentProvider.notifier).pickFromCamera();
                },
              ),
              ListTile(
                leading: const Icon(Icons.attach_file),
                title: const Text('文件（PDF / Word / Excel 等）'),
                onTap: () async {
                  Navigator.pop(context);
                  await ref.read(attachmentProvider.notifier).pickDocuments();
                },
              ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }
}

/// Horizontal preview strip shown above the text field.
class AttachmentPreviewBar extends ConsumerWidget {
  const AttachmentPreviewBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(attachmentProvider.select((s) => s.items));
    if (items.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: SizedBox(
        height: 86,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: items.length,
          separatorBuilder: (context, index) => const SizedBox(width: 8),
          itemBuilder: (context, index) {
            final attachment = items[index];
            return _AttachmentCard(
              attachment: attachment,
              onRemove: () =>
                  ref.read(attachmentProvider.notifier).remove(attachment.id),
              onRetry: attachment.hasFailed
                  ? () => ref
                        .read(attachmentProvider.notifier)
                        .retry(attachment.id)
                  : null,
            );
          },
        ),
      ),
    );
  }
}

class _AttachmentCard extends StatelessWidget {
  const _AttachmentCard({
    required this.attachment,
    required this.onRemove,
    this.onRetry,
  });

  final ChatAttachment attachment;
  final VoidCallback onRemove;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: attachment.isImage ? 86 : 168,
      child: Stack(
        children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: AppColors.of(context).inputFill,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: attachment.hasFailed
                      ? const Color(0xFFFFA39E)
                      : AppColors.of(context).border,
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: attachment.isImage
                    ? _ImageThumb(attachment: attachment)
                    : _FileThumb(attachment: attachment),
              ),
            ),
          ),
          if (attachment.isUploading)
            Positioned.fill(
              child: ColoredBox(
                color: Colors.black.withValues(alpha: 0.35),
                child: Center(
                  child: SizedBox(
                    width: 36,
                    height: 36,
                    child: CircularProgressIndicator(
                      value: attachment.uploadProgress <= 0
                          ? null
                          : attachment.uploadProgress,
                      strokeWidth: 3,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ),
          if (attachment.hasFailed)
            Positioned(
              left: 4,
              right: 4,
              bottom: 4,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (attachment.isImage &&
                      (attachment.errorMessage?.isNotEmpty ?? false))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: Text(
                        attachment.errorMessage!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 9,
                          height: 1.15,
                          color: Color(0xFFCF1322),
                          backgroundColor: Color(0xE6FFFFFF),
                        ),
                      ),
                    ),
                  TextButton(
                    onPressed: onRetry,
                    style: TextButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: const Color(0xFFCF1322),
                      minimumSize: const Size(0, 26),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      visualDensity: VisualDensity.compact,
                    ),
                    child: const Text('重试', style: TextStyle(fontSize: 12)),
                  ),
                ],
              ),
            ),
          Positioned(
            top: 2,
            right: 2,
            child: Material(
              color: Colors.black54,
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: onRemove,
                child: const Padding(
                  padding: EdgeInsets.all(3),
                  child: Icon(Icons.close, size: 14, color: Colors.white),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ImageThumb extends StatelessWidget {
  const _ImageThumb({required this.attachment});

  final ChatAttachment attachment;

  @override
  Widget build(BuildContext context) {
    final Uint8List? bytes = attachment.bytes;
    if (bytes != null) {
      return Image.memory(bytes, fit: BoxFit.cover);
    }
    if (attachment.path.isNotEmpty && File(attachment.path).existsSync()) {
      return Image.file(File(attachment.path), fit: BoxFit.cover);
    }
    return Center(
      child: Icon(Icons.image_outlined, color: AppColors.of(context).textSecondary),
    );
  }
}

class _FileThumb extends StatelessWidget {
  const _FileThumb({required this.attachment});

  final ChatAttachment attachment;

  IconData get _icon {
    final name = attachment.name.toLowerCase();
    if (name.endsWith('.pdf')) return Icons.picture_as_pdf_outlined;
    if (name.endsWith('.doc') || name.endsWith('.docx')) {
      return Icons.description_outlined;
    }
    if (name.endsWith('.xls') ||
        name.endsWith('.xlsx') ||
        name.endsWith('.csv')) {
      return Icons.table_chart_outlined;
    }
    if (name.endsWith('.ppt') || name.endsWith('.pptx')) {
      return Icons.slideshow_outlined;
    }
    return Icons.insert_drive_file_outlined;
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
      child: Row(
        children: [
          Icon(_icon, color: AppColors.primary, size: 28),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  attachment.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.of(context).textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  attachment.hasFailed
                      ? (attachment.errorMessage ?? '上传失败')
                      : attachment.isUploading
                      ? '上传中 ${(attachment.uploadProgress * 100).clamp(0, 100).toStringAsFixed(0)}%'
                      : attachment.displaySize,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: attachment.hasFailed
                        ? const Color(0xFFCF1322)
                        : AppColors.of(context).textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
