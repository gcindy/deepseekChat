import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';

/// Lightweight animated bars driven by mic amplitude samples.
class VoiceWaveform extends StatelessWidget {
  const VoiceWaveform({
    super.key,
    required this.levels,
    this.height = 48,
  });

  final List<double> levels;
  final double height;

  @override
  Widget build(BuildContext context) {
    final bars = levels.isEmpty ? List<double>.filled(24, 0.15) : levels;

    return SizedBox(
      height: height,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          for (var i = 0; i < bars.length; i++) ...[
            if (i > 0) const SizedBox(width: 3),
            Expanded(
              child: _Bar(level: bars[i]),
            ),
          ],
        ],
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({required this.level});

  final double level;

  @override
  Widget build(BuildContext context) {
    final t = level.clamp(0.08, 1.0);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 70),
      curve: Curves.easeOut,
      height: 8 + (t * 40),
      decoration: BoxDecoration(
        color: Color.lerp(
          AppColors.primary.withValues(alpha: 0.35),
          AppColors.primary,
          math.min(1, t),
        ),
        borderRadius: BorderRadius.circular(4),
      ),
    );
  }
}
