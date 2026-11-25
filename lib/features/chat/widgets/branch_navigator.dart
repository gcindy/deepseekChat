import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';

/// ChatGPT-style sibling branch switcher: ‹ 2 / 3 ›
class BranchNavigator extends StatelessWidget {
  const BranchNavigator({
    super.key,
    required this.index,
    required this.total,
    required this.onPrevious,
    required this.onNext,
  });

  /// Zero-based index among siblings.
  final int index;
  final int total;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    if (total < 2) return const SizedBox.shrink();

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _NavIcon(
          icon: Icons.chevron_left,
          tooltip: '上一个分支',
          onPressed: onPrevious,
        ),
        Text(
          '${index + 1} / $total',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: AppColors.of(context).textSecondary,
          ),
        ),
        _NavIcon(
          icon: Icons.chevron_right,
          tooltip: '下一个分支',
          onPressed: onNext,
        ),
      ],
    );
  }
}

class _NavIcon extends StatelessWidget {
  const _NavIcon({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      visualDensity: VisualDensity.compact,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
      onPressed: onPressed,
      icon: Icon(
        icon,
        size: 18,
        color: onPressed == null
            ? AppColors.of(context).border
            : AppColors.of(context).textSecondary,
      ),
    );
  }
}
