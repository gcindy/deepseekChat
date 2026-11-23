import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart' show Clipboard;
import 'package:pasteboard/pasteboard.dart';
import 'package:path/path.dart' as p;
import 'package:super_clipboard/super_clipboard.dart';

/// Result of reading the system clipboard for the chat composer.
class ComposerPasteResult {
  const ComposerPasteResult({
    this.text,
    this.files = const [],
    this.blockedFileNames = const [],
  });

  /// Plain text to insert into the composer (null/empty = skip).
  final String? text;

  /// Non-text payloads to upload as attachments.
  final List<PastedFile> files;

  /// Finder/Explorer paths that were on the pasteboard but could not be read
  /// (typical on macOS App Sandbox without a file-picker grant).
  final List<String> blockedFileNames;

  bool get hasFiles => files.isNotEmpty;
  bool get hasText => text != null && text!.isNotEmpty;
  bool get hasBlockedFiles => blockedFileNames.isNotEmpty;
}

class PastedFile {
  const PastedFile({
    required this.name,
    required this.bytes,
    required this.mimeType,
  });

  final String name;
  final Uint8List bytes;
  final String mimeType;
}

/// Image formats — macOS screenshots are TIFF exposed as synthesized PNG.
const List<(FileFormat format, String extension, String mime)>
    _pasteImageFormats = [
  (Formats.png, 'png', 'image/png'),
  (Formats.jpeg, 'jpg', 'image/jpeg'),
  (Formats.gif, 'gif', 'image/gif'),
  (Formats.webp, 'webp', 'image/webp'),
  (Formats.bmp, 'bmp', 'image/bmp'),
  (Formats.heic, 'heic', 'image/heic'),
];

/// Binary document formats only.
/// Plain text / md / csv / json snippets must go into the composer as text —
/// never as `pasted_file_*.txt` attachments. Those extensions are still accepted
/// when the user copies a real file path from Finder/Explorer.
const List<(FileFormat format, String extension, String mime)>
    _pasteDocumentFormats = [
  (Formats.pdf, 'pdf', 'application/pdf'),
  (Formats.doc, 'doc', 'application/msword'),
  (
    Formats.docx,
    'docx',
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  ),
  (Formats.xls, 'xls', 'application/vnd.ms-excel'),
  (
    Formats.xlsx,
    'xlsx',
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  ),
  (Formats.ppt, 'ppt', 'application/vnd.ms-powerpoint'),
  (
    Formats.pptx,
    'pptx',
    'application/vnd.openxmlformats-officedocument.presentationml.presentation',
  ),
];

/// Reads clipboard for composer paste: images/files upload; plain text inserts.
Future<ComposerPasteResult> readComposerPaste() async {
  final files = <PastedFile>[];
  final blocked = <String>[];
  String? text;

  // 1) Finder / Explorer file copies first (canonical bytes + filename).
  //    Includes .txt/.md when the user copied a real file, not a text snippet.
  final pathResult = await _readPasteboardFiles();
  final pathHasImage =
      pathResult.files.any((f) => f.mimeType.startsWith('image/'));
  for (final file in pathResult.files) {
    _addUnique(files, file);
  }
  blocked.addAll(pathResult.blockedNames);

  // 2) Bitmap paste (screenshots) — skip if we already got image file paths.
  //    macOS often exposes BOTH NSImage + file URL for the same copy.
  if (!pathHasImage) {
    final pasteboardImage = await _readPasteboardImage();
    if (pasteboardImage != null) {
      _addUnique(files, pasteboardImage);
      // Image bytes recovered even if the file URL was sandboxed.
      blocked.removeWhere(
        (name) => _mimeFromName(name).startsWith('image/'),
      );
    }
  }

  final clipboard = SystemClipboard.instance;
  if (clipboard == null) {
    text = await _readFlutterText();
    return ComposerPasteResult(
      text: text,
      files: files,
      blockedFileNames: blocked,
    );
  }

  try {
    final reader = await clipboard.read();
    final textParts = <String>[];

    // 3) Rich clipboard images only when nothing image-like arrived yet.
    if (!files.any((f) => f.mimeType.startsWith('image/'))) {
      final image = await _readFirstMatchingFile(
        reader,
        _pasteImageFormats,
        synthesizeFromUris: false,
      );
      if (image != null) {
        _addUnique(files, image);
        blocked.removeWhere(
          (name) => _mimeFromName(name).startsWith('image/'),
        );
      }
    }

    // 4) Fallback file URIs from super_clipboard (safe path decode).
    final uriResult = await _readFilesFromUris(reader);
    for (final file in uriResult.files) {
      _addUnique(files, file);
      blocked.removeWhere(
        (name) => name.toLowerCase() == file.name.toLowerCase(),
      );
    }
    for (final name in uriResult.blockedNames) {
      if (!blocked.contains(name)) blocked.add(name);
    }

    // 5) Document binaries still present as clipboard payloads.
    if (uriResult.files.isEmpty &&
        !files.any((f) => !f.mimeType.startsWith('image/'))) {
      for (final item in reader.items) {
        if (_itemProvidesAny(item, _pasteImageFormats)) continue;
        final doc = await _readFirstMatchingFile(
          item,
          _pasteDocumentFormats,
          synthesizeFromUris: false,
          suggestedName: await item.getSuggestedName(),
        );
        if (doc != null) {
          _addUnique(files, doc);
          blocked.removeWhere(
            (name) => name.toLowerCase() == doc.name.toLowerCase(),
          );
        }
      }
    }

    // 6) Plain text (skip Finder path dumps when files were attached).
    for (final item in reader.items) {
      if (!item.canProvide(Formats.plainText)) continue;
      try {
        final value = await item.readValue(Formats.plainText);
        if (value != null && value.isNotEmpty) textParts.add(value);
      } catch (_) {
        // Ignore text decode failures for this item.
      }
    }

    if (textParts.isNotEmpty) {
      final joined = textParts.join('\n');
      if (files.isEmpty || !_looksLikeFilePathList(joined)) {
        text = joined;
      }
    }
  } catch (_) {
    // Fall through to Flutter text / pasteboard-only result.
    text ??= await _readFlutterText();
  }

  text ??= files.isEmpty ? await _readFlutterText() : null;

  // Drop any residual synthetic text payloads; snippets belong in the field.
  files.removeWhere(
    (f) =>
        f.name.toLowerCase().startsWith('pasted_file_') &&
        f.name.toLowerCase().endsWith('.txt'),
  );

  return ComposerPasteResult(
    text: text,
    files: files,
    blockedFileNames: blocked,
  );
}

Future<String?> _readFlutterText() async {
  final data = await Clipboard.getData(Clipboard.kTextPlain);
  final text = data?.text;
  return (text != null && text.isNotEmpty) ? text : null;
}

Future<PastedFile?> _readPasteboardImage() async {
  try {
    final bytes = await Pasteboard.image;
    if (bytes == null || bytes.isEmpty) return null;
    final stamp = DateTime.now().millisecondsSinceEpoch;
    return PastedFile(
      name: 'pasted_image_$stamp.png',
      bytes: bytes,
      mimeType: 'image/png',
    );
  } catch (_) {
    return null;
  }
}

class _PathReadResult {
  const _PathReadResult({this.files = const [], this.blockedNames = const []});

  final List<PastedFile> files;
  final List<String> blockedNames;
}

Future<_PathReadResult> _readPasteboardFiles() async {
  try {
    final paths = await Pasteboard.files();
    if (paths.isEmpty) return const _PathReadResult();
    final out = <PastedFile>[];
    final blocked = <String>[];
    for (final path in paths) {
      if (path.isEmpty) continue;
      final name = p.basename(path);
      final mime = _mimeFromName(name);
      if (!_isSupportedAttachment(name, mime)) continue;
      final file = File(path);
      if (!file.existsSync()) {
        blocked.add(name);
        continue;
      }
      try {
        final bytes = await file.readAsBytes();
        if (bytes.isEmpty) {
          blocked.add(name);
          continue;
        }
        out.add(PastedFile(name: name, bytes: bytes, mimeType: mime));
      } catch (_) {
        // Sandbox often blocks reads of Finder-copied paths.
        blocked.add(name);
      }
    }
    return _PathReadResult(files: out, blockedNames: blocked);
  } catch (_) {
    return const _PathReadResult();
  }
}

Future<_PathReadResult> _readFilesFromUris(ClipboardReader reader) async {
  final out = <PastedFile>[];
  final blocked = <String>[];
  for (final item in reader.items) {
    if (!item.canProvide(Formats.fileUri)) continue;
    Uri? uri;
    try {
      uri = await item.readValue(Formats.fileUri);
    } catch (_) {
      continue;
    }
    if (uri == null) continue;

    final path = _safeFilePath(uri);
    if (path == null) continue;
    final name = p.basename(path);
    final mime = _mimeFromName(name);
    // Only accept image/document types we already support.
    if (!_isSupportedAttachment(name, mime)) continue;
    final file = File(path);
    if (!file.existsSync()) {
      blocked.add(name);
      continue;
    }

    try {
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) {
        blocked.add(name);
        continue;
      }
      out.add(PastedFile(name: name, bytes: bytes, mimeType: mime));
    } catch (_) {
      blocked.add(name);
    }
  }
  return _PathReadResult(files: out, blockedNames: blocked);
}

String? _safeFilePath(Uri uri) {
  if (uri.scheme != 'file') return null;
  try {
    // macOS may give file://hostname/path — strip authority manually.
    if (uri.hasAuthority &&
        uri.host.isNotEmpty &&
        uri.host != 'localhost' &&
        uri.host != '127.0.0.1') {
      return null;
    }
    if (uri.hasAuthority) {
      return Uri.decodeComponent(uri.path);
    }
    return uri.toFilePath(windows: Platform.isWindows);
  } catch (_) {
    final path = uri.path;
    return path.isEmpty ? null : Uri.decodeComponent(path);
  }
}

bool _itemProvidesAny(
  DataReader item,
  List<(FileFormat, String, String)> formats,
) {
  return formats.any((e) => item.canProvide(e.$1));
}

void _addUnique(List<PastedFile> files, PastedFile next) {
  if (_alreadyHasFile(files, next)) return;
  files.add(next);
}

bool _alreadyHasFile(List<PastedFile> files, PastedFile next) {
  for (final existing in files) {
    if (identical(existing.bytes, next.bytes)) return true;
    if (existing.bytes.length != next.bytes.length) continue;
    // Same payload under different names (bitmap + file URL).
    if (_bytesEqual(existing.bytes, next.bytes)) return true;
    // Same image roughly: equal length + matching head/tail samples.
    if (existing.mimeType.startsWith('image/') &&
        next.mimeType.startsWith('image/') &&
        _bytesSameSample(existing.bytes, next.bytes)) {
      return true;
    }
  }
  return false;
}

bool _bytesEqual(Uint8List a, Uint8List b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

bool _bytesSameSample(Uint8List a, Uint8List b) {
  if (a.length != b.length || a.isEmpty) return false;
  const sample = 64;
  final n = a.length < sample ? a.length : sample;
  for (var i = 0; i < n; i++) {
    if (a[i] != b[i]) return false;
    if (a[a.length - 1 - i] != b[b.length - 1 - i]) return false;
  }
  return true;
}

Future<PastedFile?> _readFirstMatchingFile(
  DataReader reader,
  List<(FileFormat format, String extension, String mime)> candidates, {
  required bool synthesizeFromUris,
  String? suggestedName,
}) async {
  final suggested = suggestedName ?? await reader.getSuggestedName();
  for (final entry in candidates) {
    final format = entry.$1;
    final extension = entry.$2;
    final mime = entry.$3;
    if (!reader.canProvide(format)) continue;

    Uint8List? bytes;
    try {
      bytes = await _readFileBytes(
        reader,
        format,
        synthesizeFromUris: synthesizeFromUris,
      );
    } catch (_) {
      continue;
    }
    if (bytes == null || bytes.isEmpty) continue;

    final name = _resolveFileName(
      suggestedName: suggested,
      fallbackExtension: extension,
      mime: mime,
    );
    return PastedFile(name: name, bytes: bytes, mimeType: mime);
  }
  return null;
}

Future<Uint8List?> _readFileBytes(
  DataReader reader,
  FileFormat format, {
  required bool synthesizeFromUris,
}) {
  final completer = Completer<Uint8List?>();
  final progress = reader.getFile(
    format,
    (file) async {
      try {
        final bytes = await file.readAll();
        if (!completer.isCompleted) completer.complete(bytes);
      } catch (e, st) {
        if (!completer.isCompleted) completer.completeError(e, st);
      }
    },
    onError: (e) {
      if (!completer.isCompleted) completer.completeError(e);
    },
    // Avoid super_clipboard crashing on file://hostname/... URIs.
    synthesizeFilesFromURIs: synthesizeFromUris,
  );
  if (progress == null && !completer.isCompleted) {
    completer.complete(null);
  }
  return completer.future;
}

String _resolveFileName({
  required String? suggestedName,
  required String fallbackExtension,
  required String mime,
}) {
  final stamp = DateTime.now().millisecondsSinceEpoch;
  if (suggestedName != null && suggestedName.trim().isNotEmpty) {
    final base = suggestedName.trim();
    if (p.extension(base).isNotEmpty) return base;
    return '$base.$fallbackExtension';
  }
  final prefix = mime.startsWith('image/') ? 'pasted_image' : 'pasted_file';
  return '${prefix}_$stamp.$fallbackExtension';
}

String _mimeFromName(String name) {
  final ext = p.extension(name).toLowerCase();
  return switch (ext) {
    '.jpg' || '.jpeg' => 'image/jpeg',
    '.png' => 'image/png',
    '.gif' => 'image/gif',
    '.webp' => 'image/webp',
    '.bmp' => 'image/bmp',
    '.heic' => 'image/heic',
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
    _ => 'application/octet-stream',
  };
}

bool _isSupportedAttachment(String name, String mime) {
  if (mime.startsWith('image/')) return true;
  const allowed = {
    '.pdf',
    '.doc',
    '.docx',
    '.xls',
    '.xlsx',
    '.ppt',
    '.pptx',
    '.txt',
    '.md',
    '.csv',
    '.json',
    '.png',
    '.jpg',
    '.jpeg',
    '.gif',
    '.webp',
    '.bmp',
    '.heic',
  };
  return allowed.contains(p.extension(name).toLowerCase());
}

bool _looksLikeFilePathList(String text) {
  final lines = text
      .split(RegExp(r'\r?\n'))
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList();
  if (lines.isEmpty) return false;
  return lines.every(_looksLikeFilePath);
}

bool _looksLikeFilePath(String value) {
  if (value.startsWith('file:')) return true;
  if (value.startsWith('/')) return true;
  if (RegExp(r'^[A-Za-z]:[\\/]').hasMatch(value)) return true;
  return false;
}
