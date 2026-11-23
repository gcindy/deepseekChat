import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:uuid/uuid.dart';

import '../../../core/network/dio_client.dart';
import '../models/chat_attachment.dart';
import '../services/attachment_uploader.dart';
import '../services/deepseek_api.dart';
import 'settings_provider.dart';

const _uuid = Uuid();

final attachmentUploaderProvider = Provider<AttachmentUploader>((ref) {
  return AttachmentUploader(ref.watch(dioProvider));
});

class AttachmentState {
  const AttachmentState({this.items = const [], this.isBusy = false});

  final List<ChatAttachment> items;
  final bool isBusy;

  bool get hasItems => items.isNotEmpty;
  bool get allReady => items.isNotEmpty && items.every((a) => a.canSend);
  bool get anyUploading => items.any((a) => a.isUploading);
  bool get anyFailed => items.any((a) => a.hasFailed);

  /// Ready to send when there is text OR attachments; attachments must be ready.
  bool canSendWithText(String text) {
    final hasText = text.trim().isNotEmpty;
    if (!hasItems) return hasText;
    if (anyUploading || anyFailed) return false;
    return allReady && (hasText || hasItems);
  }

  AttachmentState copyWith({List<ChatAttachment>? items, bool? isBusy}) {
    return AttachmentState(
      items: items ?? this.items,
      isBusy: isBusy ?? this.isBusy,
    );
  }
}

class AttachmentNotifier extends Notifier<AttachmentState> {
  final ImagePicker _imagePicker = ImagePicker();
  final Map<String, CancelToken> _cancelTokens = {};

  @override
  AttachmentState build() {
    ref.onDispose(() {
      for (final token in _cancelTokens.values) {
        token.cancel('disposed');
      }
      _cancelTokens.clear();
    });
    return const AttachmentState();
  }

  Future<void> pickFromGallery() async {
    final files = await _imagePicker.pickMultiImage(imageQuality: 85);
    if (files.isEmpty) return;
    for (final file in files) {
      await _addPickedImage(file);
    }
  }

  Future<void> pickFromCamera() async {
    final file = await _imagePicker.pickImage(
      source: ImageSource.camera,
      imageQuality: 85,
    );
    if (file == null) return;
    await _addPickedImage(file);
  }

  Future<void> pickDocuments() async {
    final result = await FilePicker.platform.pickFiles(
      allowMultiple: true,
      type: FileType.custom,
      allowedExtensions: const [
        'pdf',
        'doc',
        'docx',
        'xls',
        'xlsx',
        'ppt',
        'pptx',
        'txt',
        'md',
        'csv',
        'json',
        'png',
        'jpg',
        'jpeg',
        'gif',
        'webp',
      ],
      withData: false,
    );
    if (result == null) return;

    for (final file in result.files) {
      final path = file.path;
      Uint8List? bytes = file.bytes;
      if ((path == null || path.isEmpty) && bytes == null) continue;

      final name = file.name;
      final mime = mimeFromName(name);
      final kind = kindFromMimeOrName(mime, name);
      final size = file.size;
      final attachment = ChatAttachment(
        id: _uuid.v4(),
        name: name,
        path: path ?? '',
        mimeType: mime,
        sizeBytes: size,
        kind: kind,
        bytes: bytes,
        status: AttachmentUploadStatus.local,
      );
      await _enqueueAndPrepare(attachment);
    }
  }

  Future<void> _addPickedImage(XFile file) async {
    final bytes = await file.readAsBytes();
    final name = file.name.isNotEmpty
        ? file.name
        : 'image_${DateTime.now().millisecondsSinceEpoch}.jpg';
    final mime = file.mimeType ?? mimeFromName(name, fallback: 'image/jpeg');
    final attachment = ChatAttachment(
      id: _uuid.v4(),
      name: name,
      path: file.path,
      mimeType: mime,
      sizeBytes: bytes.length,
      kind: AttachmentKind.image,
      bytes: bytes,
      status: AttachmentUploadStatus.local,
    );
    await _enqueueAndPrepare(attachment);
  }

  /// Add an in-memory paste / drop payload and start upload preparation.
  Future<void> addFromBytes({
    required String name,
    required Uint8List bytes,
    String? mimeType,
  }) async {
    if (bytes.isEmpty) return;
    // Same paste often yields bitmap + file URL with identical bytes.
    final duplicate = state.items.any(
      (item) =>
          item.bytes != null &&
          item.bytes!.length == bytes.length &&
          _bytesEqual(item.bytes!, bytes),
    );
    if (duplicate) return;

    final mime = mimeType ?? mimeFromName(name);
    final kind = kindFromMimeOrName(mime, name);
    final attachment = ChatAttachment(
      id: _uuid.v4(),
      name: name,
      path: '',
      mimeType: mime,
      sizeBytes: bytes.length,
      kind: kind,
      bytes: bytes,
      status: AttachmentUploadStatus.local,
    );
    await _enqueueAndPrepare(attachment);
  }

  static bool _bytesEqual(Uint8List a, Uint8List b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  Future<void> _enqueueAndPrepare(ChatAttachment attachment) async {
    state = state.copyWith(items: [...state.items, attachment], isBusy: true);
    await prepareAttachment(attachment.id);
    state = state.copyWith(isBusy: state.anyUploading);
  }

  Future<void> prepareAttachment(String id) async {
    final index = state.items.indexWhere((a) => a.id == id);
    if (index < 0) return;

    final current = state.items[index];
    final needsUpload = !(current.isImage &&
        current.sizeBytes <= kInlineImageMaxBytes);
    final apiKey = ref.read(settingsProvider).resolvedApiKey;
    // Inline images are prepared locally (base64) — only Files API uploads
    // require a key up front. Send still checks hasApiKey.
    if (needsUpload && apiKey.isEmpty) {
      _patch(
        id,
        current.copyWith(
          status: AttachmentUploadStatus.failed,
          errorMessage: '请先配置 DeepSeek API Key',
        ),
      );
      return;
    }

    final cancel = CancelToken();
    _cancelTokens[id] = cancel;

    _patch(
      id,
      current.copyWith(
        status: needsUpload
            ? AttachmentUploadStatus.uploading
            : AttachmentUploadStatus.preparing,
        uploadProgress: 0,
        clearError: true,
      ),
    );

    try {
      final uploader = ref.read(attachmentUploaderProvider);
      final prepared = await uploader.prepare(
        attachment: current,
        apiKey: apiKey,
        cancelToken: cancel,
        onProgress: (progress) {
          final latest = state.items.where((a) => a.id == id).firstOrNull;
          if (latest == null) return;
          // Never mark ready here — only the final prepare() result may.
          // Otherwise we can briefly set ready without fileId/base64.
          if (latest.isReady || latest.hasFailed) return;
          _patch(
            id,
            latest.copyWith(
              uploadProgress: progress.clamp(0.0, 0.99),
              status: needsUpload
                  ? AttachmentUploadStatus.uploading
                  : AttachmentUploadStatus.preparing,
            ),
          );
        },
      );
      _patch(id, prepared);
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) return;
      _patch(
        id,
        current.copyWith(
          status: AttachmentUploadStatus.failed,
          errorMessage: '上传中断，请重试',
        ),
      );
    } on DeepSeekApiException catch (e) {
      _patch(
        id,
        current.copyWith(
          status: AttachmentUploadStatus.failed,
          errorMessage: e.message,
        ),
      );
    } catch (e) {
      _patch(
        id,
        current.copyWith(
          status: AttachmentUploadStatus.failed,
          errorMessage: '处理附件失败：$e',
        ),
      );
    } finally {
      _cancelTokens.remove(id);
      state = state.copyWith(isBusy: state.anyUploading);
    }
  }

  Future<void> retry(String id) => prepareAttachment(id);

  void remove(String id) {
    _cancelTokens.remove(id)?.cancel('removed');
    state = state.copyWith(
      items: state.items.where((a) => a.id != id).toList(),
      isBusy: state.items.where((a) => a.id != id).any((a) => a.isUploading),
    );
  }

  void clear() {
    for (final token in _cancelTokens.values) {
      token.cancel('cleared');
    }
    _cancelTokens.clear();
    state = const AttachmentState();
  }

  /// Snapshot ready attachments for sending, then clear composer tray.
  List<ChatAttachment> takeReadyAttachments() {
    final ready = state.items.where((a) => a.canSend).toList();
    clear();
    return ready;
  }

  void _patch(String id, ChatAttachment next) {
    state = state.copyWith(
      items: [
        for (final item in state.items)
          if (item.id == id) next else item,
      ],
    );
  }
}

final attachmentProvider =
    NotifierProvider<AttachmentNotifier, AttachmentState>(
      AttachmentNotifier.new,
    );
