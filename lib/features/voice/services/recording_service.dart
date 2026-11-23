import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

/// Thin wrapper around `record` for DeepSeek ASR-compatible WAV capture.
class RecordingService {
  RecordingService() : _recorder = AudioRecorder();

  final AudioRecorder _recorder;
  StreamSubscription<Amplitude>? _amplitudeSub;
  final _amplitudeController = StreamController<double>.broadcast();
  DateTime? _startedAt;
  String? _path;

  Stream<double> get amplitudeStream => _amplitudeController.stream;

  bool get isRecording => _startedAt != null;

  Duration get elapsed {
    final start = _startedAt;
    if (start == null) return Duration.zero;
    return DateTime.now().difference(start);
  }

  Future<bool> hasPermission() => _recorder.hasPermission();

  Future<void> start() async {
    if (isRecording) return;

    final permitted = await hasPermission();
    if (!permitted) {
      throw StateError('麦克风权限未授予');
    }

    final dir = await getTemporaryDirectory();
    _path = p.join(
      dir.path,
      'asr_${DateTime.now().millisecondsSinceEpoch}.wav',
    );

    // DeepSeek ASR: 16-bit PCM WAV, 8–48 kHz. Prefer 16 kHz mono.
    await _recorder.start(
      const RecordConfig(
        encoder: AudioEncoder.wav,
        sampleRate: 16000,
        numChannels: 1,
        bitRate: 256000,
      ),
      path: _path!,
    );

    _startedAt = DateTime.now();
    await _amplitudeSub?.cancel();
    _amplitudeSub = _recorder
        .onAmplitudeChanged(const Duration(milliseconds: 70))
        .listen((amp) {
      // Normalize dBFS-ish values into 0..1 for waveform bars.
      final normalized = ((amp.current + 50) / 50).clamp(0.05, 1.0);
      if (!_amplitudeController.isClosed) {
        _amplitudeController.add(normalized);
      }
    });
  }

  /// Stops recording and returns the WAV file path (or null if cancelled early).
  Future<String?> stop() async {
    final path = await _recorder.stop();
    await _amplitudeSub?.cancel();
    _amplitudeSub = null;
    _startedAt = null;
    final resolved = path ?? _path;
    _path = null;
    return resolved;
  }

  Future<void> cancel() async {
    final path = await stop();
    if (path != null) {
      try {
        final file = File(path);
        if (await file.exists()) await file.delete();
      } catch (_) {}
    }
  }

  Future<void> dispose() async {
    await _amplitudeSub?.cancel();
    await _amplitudeController.close();
    await _recorder.dispose();
  }
}
