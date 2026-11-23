import 'dart:typed_data';

/// Local / remote attachment lifecycle for the composer & chat payload.
enum AttachmentKind { image, document }

enum AttachmentUploadStatus {
  /// Selected locally, not yet prepared.
  local,

  /// Encoding as base64 / preparing multipart.
  preparing,

  /// Uploading to DeepSeek Files API.
  uploading,

  /// Ready to send (has fileId and/or base64 data URL).
  ready,

  /// Upload / encode failed.
  failed,
}

class ChatAttachment {
  const ChatAttachment({
    required this.id,
    required this.name,
    required this.path,
    required this.mimeType,
    required this.sizeBytes,
    required this.kind,
    this.bytes,
    this.fileId,
    this.base64DataUrl,
    this.uploadProgress = 0,
    this.status = AttachmentUploadStatus.local,
    this.errorMessage,
  });

  final String id;
  final String name;

  /// Local filesystem path (may be empty on some platforms after pick).
  final String path;
  final String mimeType;
  final int sizeBytes;
  final AttachmentKind kind;

  /// In-memory bytes when path is unavailable or for base64 encoding.
  final Uint8List? bytes;

  /// DeepSeek Files API id (`file-api-...`).
  final String? fileId;

  /// `data:<mime>;base64,...` for small images (inline `file_data`).
  final String? base64DataUrl;

  /// 0.0 – 1.0 while [status] is uploading / preparing.
  final double uploadProgress;

  final AttachmentUploadStatus status;
  final String? errorMessage;

  bool get isImage => kind == AttachmentKind.image;
  bool get isReady => status == AttachmentUploadStatus.ready;
  bool get isUploading =>
      status == AttachmentUploadStatus.uploading ||
      status == AttachmentUploadStatus.preparing;
  bool get hasFailed => status == AttachmentUploadStatus.failed;

  /// Prefer Files API id; fall back to inline base64 for small images.
  bool get canSend =>
      isReady && (fileId != null || (base64DataUrl != null && isImage));

  String get displaySize {
    if (sizeBytes < 1024) return '$sizeBytes B';
    if (sizeBytes < 1024 * 1024) {
      return '${(sizeBytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(sizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  ChatAttachment copyWith({
    String? id,
    String? name,
    String? path,
    String? mimeType,
    int? sizeBytes,
    AttachmentKind? kind,
    Uint8List? bytes,
    String? fileId,
    String? base64DataUrl,
    double? uploadProgress,
    AttachmentUploadStatus? status,
    String? errorMessage,
    bool clearError = false,
    bool clearFileId = false,
    bool clearBase64 = false,
  }) {
    return ChatAttachment(
      id: id ?? this.id,
      name: name ?? this.name,
      path: path ?? this.path,
      mimeType: mimeType ?? this.mimeType,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      kind: kind ?? this.kind,
      bytes: bytes ?? this.bytes,
      fileId: clearFileId ? null : (fileId ?? this.fileId),
      base64DataUrl: clearBase64 ? null : (base64DataUrl ?? this.base64DataUrl),
      uploadProgress: uploadProgress ?? this.uploadProgress,
      status: status ?? this.status,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }

  /// OpenAI / DeepSeek multimodal content part.
  Map<String, dynamic> toContentPart() {
    if (fileId != null) {
      return {
        'type': 'file',
        'file_id': fileId,
      };
    }
    if (base64DataUrl != null) {
      return {
        'type': 'file',
        'file_data': base64DataUrl,
        'filename': name,
      };
    }
    throw StateError('Attachment $name is not ready for API payload');
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'path': path,
        'mimeType': mimeType,
        'sizeBytes': sizeBytes,
        'kind': kind.name,
        'fileId': fileId,
        'base64DataUrl': base64DataUrl,
        'uploadProgress': uploadProgress,
        'status': status.name,
        'errorMessage': errorMessage,
      };

  factory ChatAttachment.fromJson(Map<String, dynamic> json) {
    return ChatAttachment(
      id: json['id'] as String,
      name: json['name'] as String,
      path: json['path'] as String? ?? '',
      mimeType: json['mimeType'] as String? ?? 'application/octet-stream',
      sizeBytes: json['sizeBytes'] as int? ?? 0,
      kind: AttachmentKind.values.byName(json['kind'] as String? ?? 'document'),
      fileId: json['fileId'] as String?,
      base64DataUrl: json['base64DataUrl'] as String?,
      uploadProgress: (json['uploadProgress'] as num?)?.toDouble() ?? 0,
      status: AttachmentUploadStatus.values.byName(
        json['status'] as String? ?? AttachmentUploadStatus.local.name,
      ),
      errorMessage: json['errorMessage'] as String?,
    );
  }
}
