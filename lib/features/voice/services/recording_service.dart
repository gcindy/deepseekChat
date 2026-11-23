import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import 'wav_writer.dart';

/// Captures mic audio as 16-bit PCM and wraps it into a DeepSeek ASR WAV.
///
/// On macOS, `AudioEncoder.wav` goes through `AVAudioFile` and can fail with
/// `com.apple.coreaudio.avfaudio error 2003334207` (`wht?`). Recording raw
/// PCM then writing the WAV header ourselves avoids that path.
class RecordingService {
  RecordingService() : _recorder = AudioRecorder();

  static const int sampleRate = 16000;
  static const int numChannels = 1;

  final AudioRecorder _recorder;
  StreamSubscription<Amplitude>? _amplitudeSub;
  final _amplitudeController = StreamController<double>.broadcast();
  DateTime? _startedAt;
  String? _pcmPath;
  String? _wavPath;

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
      throw StateError('麦克风权限未授予，请在系统设置中允许 DeepSeekChat 使用麦克风');
    }

    final dir = await getTemporaryDirectory();
    await dir.create(recursive: true);
    final stamp = DateTime.now().millisecondsSinceEpoch;
    _pcmPath = p.join(dir.path, 'asr_$stamp.pcm');
    _wavPath = p.join(dir.path, 'asr_$stamp.wav');

    try {
      await _recorder.start(
        const RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: sampleRate,
          numChannels: numChannels,
        ),
        path: _pcmPath!,
      );
    } on PlatformException catch (e) {
      throw StateError(_mapStartError(e));
    } catch (e) {
      throw StateError('无法开始录音：$e');
    }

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

  /// Stops recording and returns a 16-bit PCM WAV path (or null if cancelled).
  Future<String?> stop() async {
    final path = await _recorder.stop();
    await _amplitudeSub?.cancel();
    _amplitudeSub = null;
    _startedAt = null;

    final pcmPath = path ?? _pcmPath;
    final wavPath = _wavPath;
    _pcmPath = null;
    _wavPath = null;

    if (pcmPath == null || pcmPath.isEmpty || wavPath == null) {
      return null;
    }

    final pcmFile = File(pcmPath);
    if (!await pcmFile.exists() || await pcmFile.length() == 0) {
      try {
        if (await pcmFile.exists()) await pcmFile.delete();
      } catch (_) {}
      return null;
    }

    try {
      await WavWriter.wrapPcm16File(
        pcmFile: pcmFile,
        wavPath: wavPath,
        sampleRate: sampleRate,
        numChannels: numChannels,
      );
    } finally {
      try {
        if (await pcmFile.exists()) await pcmFile.delete();
      } catch (_) {}
    }

    return wavPath;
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

  static String _mapStartError(PlatformException e) {
    final details = '${e.message ?? ''} ${e.details ?? ''}'.toLowerCase();
    if (details.contains('2003334207') ||
        details.contains('avfaudio') ||
        details.contains('avaudiofile')) {
      return '无法启动麦克风录音，请检查系统麦克风权限后重试';
    }
    if (details.contains('permission') || details.contains('denied')) {
      return '麦克风权限未授予，请在系统设置中允许使用麦克风';
    }
    if (details.contains('no audio input') || details.contains('no input')) {
      return '未检测到可用麦克风，请检查输入设备后重试';
    }
    return '无法开始录音：${e.message ?? e.code}';
  }
}
