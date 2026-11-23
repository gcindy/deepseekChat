import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;

import '../../../core/constants/api_constants.dart';
import '../models/chat_attachment.dart';
import 'deepseek_api.dart';

/// Threshold: images smaller than this use inline base64 `file_data`.
/// DeepSeek allows up to 32 MiB per inline image.
const int kInlineImageMaxBytes = 32 * 1024 * 1024; // 32 MiB

/// Resolves DeepSeek Files API `purpose` from attachment kind / extension.
String purposeForAttachment(ChatAttachment attachment) {
  final ext = p.extension(attachment.name).toLowerCase();
  if (attachment.isImage) {
    return 'user_data';
  }
  // PDF / Office → text_recognition (parsed on upload).
  const parseExts = {
    '.pdf',
    '.doc',
    '.docx',
    '.ppt',
    '.pptx',
    '.bmp',
    '.tiff',
    '.tif',
  };
  if (parseExts.contains(ext)) {
    return 'text_recognition';
  }
  // txt / md / csv / xlsx / epub …
  return 'user_data';
}

String mimeFromName(String name, {String? fallback}) {
  final ext = p.extension(name).toLowerCase();
  return switch (ext) {
    '.jpg' || '.jpeg' => 'image/jpeg',
    '.png' => 'image/png',
    '.gif' => 'image/gif',
    '.webp' => 'image/webp',
    '.pdf' => 'application/pdf',
    '.doc' => 'application/msword',
    '.docx' =>
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    '.xls' => 'application/vnd.ms-excel',
    '.xlsx' =>
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    '.ppt' => 'application/vnd.ms-powerpoint',
    '.pptx' =>
      'application/vnd.openxmlformats-officedocument.presentationml.presentation',
    '.txt' => 'text/plain',
    '.md' => 'text/markdown',
    '.csv' => 'text/csv',
    '.json' => 'application/json',
    _ => fallback ?? 'application/octet-stream',
  };
}

AttachmentKind kindFromMimeOrName(String mime, String name) {
  if (mime.startsWith('image/')) return AttachmentKind.image;
  final ext = p.extension(name).toLowerCase();
  if (const {'.jpg', '.jpeg', '.png', '.gif', '.webp'}.contains(ext)) {
    return AttachmentKind.image;
  }
  return AttachmentKind.document;
}

class UploadedFileResult {
  const UploadedFileResult({
    required this.fileId,
    required this.filename,
    required this.bytes,
    required this.purpose,
  });

  final String fileId;
  final String filename;
  final int bytes;
  final String purpose;
}

/// Handles base64 inlining + DeepSeek Files API uploads with progress.
class AttachmentUploader {
  AttachmentUploader(this._dio);

  final Dio _dio;

  Future<Uint8List> readBytes(ChatAttachment attachment) async {
    if (attachment.bytes != null) return attachment.bytes!;
    if (attachment.path.isEmpty) {
      throw DeepSeekApiException('无法读取文件：${attachment.name}');
    }
    return File(attachment.path).readAsBytes();
  }

  /// Prepare one attachment: small image → base64; otherwise Files API upload.
  Future<ChatAttachment> prepare({
    required ChatAttachment attachment,
    required String apiKey,
    required void Function(double progress) onProgress,
    CancelToken? cancelToken,
  }) async {
    final bytes = await readBytes(attachment);
    onProgress(0.05);

    final useInline =
        attachment.isImage && bytes.length <= kInlineImageMaxBytes;

    if (useInline) {
      onProgress(0.4);
      final b64 = base64Encode(bytes);
      final dataUrl = 'data:${attachment.mimeType};base64,$b64';
      onProgress(1);
      return attachment.copyWith(
        bytes: bytes,
        sizeBytes: bytes.length,
        base64DataUrl: dataUrl,
        clearFileId: true,
        status: AttachmentUploadStatus.ready,
        uploadProgress: 1,
        clearError: true,
      );
    }

    final purpose = purposeForAttachment(attachment);
    final uploaded = await uploadFile(
      apiKey: apiKey,
      filename: attachment.name,
      bytes: bytes,
      purpose: purpose,
      onProgress: onProgress,
      cancelToken: cancelToken,
    );

    return attachment.copyWith(
      bytes: bytes,
      sizeBytes: bytes.length,
      fileId: uploaded.fileId,
      clearBase64: true,
      status: AttachmentUploadStatus.ready,
      uploadProgress: 1,
      clearError: true,
    );
  }

  Future<UploadedFileResult> uploadFile({
    required String apiKey,
    required String filename,
    required Uint8List bytes,
    required String purpose,
    required void Function(double progress) onProgress,
    CancelToken? cancelToken,
  }) async {
    if (apiKey.trim().isEmpty) {
      throw DeepSeekApiException('请先配置 DeepSeek API Key');
    }

    final mime = mimeFromName(filename);
    final form = FormData.fromMap({
      // DeepSeek requires `purpose` before `file` for document parsing.
      'purpose': purpose,
      'file': MultipartFile.fromBytes(
        bytes,
        filename: filename,
        contentType: DioMediaType.parse(mime),
      ),
    });

    try {
      final response = await _dio.post<Map<String, dynamic>>(
        ApiConstants.filesPath,
        data: form,
        options: Options(
          // Critical: leave contentType unset so Dio attaches the multipart
          // boundary for FormData. A global application/json breaks uploads.
          contentType: null,
          headers: {
            'Authorization': 'Bearer $apiKey',
            'Accept': 'application/json',
          },
          // Document parsing can take a while after upload finishes.
          receiveTimeout: const Duration(minutes: 10),
          sendTimeout: const Duration(minutes: 5),
        ),
        cancelToken: cancelToken,
        onSendProgress: (sent, total) {
          if (total <= 0) {
            onProgress(0.1);
            return;
          }
          // Reserve last 10% for server-side parse wait.
          onProgress((sent / total) * 0.9);
        },
      );

      onProgress(1);
      final data = response.data;
      if (data == null || data['id'] == null) {
        throw DeepSeekApiException('文件上传成功但未返回 file_id');
      }

      return UploadedFileResult(
        fileId: data['id'] as String,
        filename: data['filename'] as String? ?? filename,
        bytes: data['bytes'] as int? ?? bytes.length,
        purpose: data['purpose'] as String? ?? purpose,
      );
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel) rethrow;
      throw _mapUploadError(e);
    }
  }

  DeepSeekApiException _mapUploadError(DioException e) {
    final status = e.response?.statusCode;
    final data = e.response?.data;
    String? serverMessage;
    if (data is Map) {
      final err = data['error'];
      if (err is Map) {
        serverMessage = err['message']?.toString();
      }
    }

    if (e.type == DioExceptionType.connectionError ||
        e.type == DioExceptionType.connectionTimeout) {
      return DeepSeekApiException('网络连接失败，文件上传中断');
    }

    return DeepSeekApiException(
      serverMessage ?? '文件上传失败（${status ?? e.type.name}）',
      statusCode: status,
    );
  }
}
