import 'package:flutter/material.dart';

/// Brand mark used in the sidebar and empty chat state.
class AppLogo extends StatelessWidget {
  const AppLogo({
    super.key,
    this.size = 22,
    this.borderRadius,
  });

  final double size;
  final double? borderRadius;

  @override
  Widget build(BuildContext context) {
    final radius = borderRadius ?? size * 0.22;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Image.asset(
        'assets/icon/app_icon.png',
        width: size,
        height: size,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, _, _) => Icon(
          Icons.pets_rounded,
          size: size * 0.9,
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
    );
  }
}
