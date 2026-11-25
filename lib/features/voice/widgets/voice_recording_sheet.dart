import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../chat/providers/settings_provider.dart';
import '../../chat/services/deepseek_api.dart';
import '../services/asr_service.dart';
import '../services/recording_service.dart';
import 'voice_waveform.dart';

enum _SheetPhase { recording, transcribing }

/// Bottom sheet: record → ASR → returns transcript (or null if cancelled).
class VoiceRecordingSheet extends ConsumerStatefulWidget {
  const VoiceRecordingSheet({super.key});

  /// Shows the sheet and returns recognized text, or null.
  static Future<String?> show(BuildContext context) {
    return showModalBottomSheet<String>(
      context: context,
      isDismissible: false,
      enableDrag: false,
      backgroundColor: AppColors.of(context).surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => const VoiceRecordingSheet(),
    );
  }

  @override
  ConsumerState<VoiceRecordingSheet> createState() =>
      _VoiceRecordingSheetState();
}

class _VoiceRecordingSheetState extends ConsumerState<VoiceRecordingSheet> {
  final RecordingService _recorder = RecordingService();
  final List<double> _levels = List<double>.filled(28, 0.12);
  StreamSubscription<double>? _ampSub;
  Timer? _tick;
  Duration _elapsed = Duration.zero;
  _SheetPhase _phase = _SheetPhase.recording;
  String? _error;
  CancelToken? _asrCancel;
  bool _finishing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _begin());
  }

  @override
  void dispose() {
    _tick?.cancel();
    _ampSub?.cancel();
    _asrCancel?.cancel();
    unawaited(_recorder.dispose());
    super.dispose();
  }

  Future<void> _begin() async {
    try {
      await _recorder.start();
      _ampSub = _recorder.amplitudeStream.listen((level) {
        if (!mounted) return;
        setState(() {
          _levels.removeAt(0);
          _levels.add(level);
        });
      });
      _tick = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted || !_recorder.isRecording) return;
        setState(() => _elapsed = _recorder.elapsed);
        // Soft cap near ASR 120s limit.
        if (_elapsed.inSeconds >= 118) {
          unawaited(_finishAndTranscribe());
        }
      });
      if (mounted) setState(() {});
    } catch (e) {
      if (!mounted) return;
      final message = e.toString()
          .replaceFirst('Bad state: ', '')
          .replaceFirst('Exception: ', '');
      setState(() => _error = message);
    }
  }

  Future<void> _cancel() async {
    _asrCancel?.cancel('user_cancel');
    await _recorder.cancel();
    if (mounted) Navigator.of(context).pop(null);
  }

  Future<void> _finishAndTranscribe() async {
    if (_finishing) return;
    _finishing = true;
    _tick?.cancel();

    final apiKey = ref.read(settingsProvider).resolvedApiKey;
    if (apiKey.isEmpty) {
      await _recorder.cancel();
      if (mounted) {
        setState(() {
          _error = '请先配置 DeepSeek API Key';
          _finishing = false;
        });
      }
      return;
    }

    setState(() {
      _phase = _SheetPhase.transcribing;
      _error = null;
    });

    String? path;
    try {
      path = await _recorder.stop();
      if (path == null || path.isEmpty) {
        throw DeepSeekApiException('录音失败，请重试');
      }

      _asrCancel = CancelToken();
      final result = await ref
          .read(asrServiceProvider)
          .transcribe(apiKey: apiKey, filePath: path, cancelToken: _asrCancel);

      if (!mounted) return;
      Navigator.of(context).pop(result.text);
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) {
        if (mounted) Navigator.of(context).pop(null);
        return;
      }
      if (mounted) {
        setState(() {
          _error = '网络错误，识别失败';
          _phase = _SheetPhase.recording;
          _finishing = false;
        });
      }
    } on DeepSeekApiException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _phase = _SheetPhase.recording;
          _finishing = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = '识别失败：$e';
          _phase = _SheetPhase.recording;
          _finishing = false;
        });
      }
    } finally {
      if (path != null) {
        try {
          final file = File(path);
          if (await file.exists()) await file.delete();
        } catch (_) {}
      }
    }
  }

  String get _timeLabel {
    final m = _elapsed.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = _elapsed.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final isTranscribing = _phase == _SheetPhase.transcribing;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.of(context).border,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              isTranscribing ? '正在识别…' : '正在聆听',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppColors.of(context).textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              isTranscribing ? '请稍候，DeepSeek ASR 处理中' : '松开发送 · 最长 2 分钟',
              style: TextStyle(
                fontSize: 13,
                color: AppColors.of(context).textSecondary,
              ),
            ),
            const SizedBox(height: 20),
            if (isTranscribing)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 18),
                child: CircularProgressIndicator(strokeWidth: 2.5),
              )
            else
              VoiceWaveform(levels: List<double>.from(_levels)),
            const SizedBox(height: 12),
            Text(
              _timeLabel,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w600,
                fontFeatures: [FontFeature.tabularFigures()],
                color: AppColors.of(context).textPrimary,
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Color(0xFFCF1322), fontSize: 13),
              ),
            ],
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: isTranscribing ? null : _cancel,
                    child: const Text('取消'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: isTranscribing ? null : _finishAndTranscribe,
                    icon: const Icon(Icons.check, size: 18),
                    label: const Text('完成识别'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
