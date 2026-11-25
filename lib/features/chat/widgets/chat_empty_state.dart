import 'package:flutter/material.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/app_logo.dart';

/// Centered empty chat greeting (DeepSeek-style).
class ChatEmptyState extends StatelessWidget {
  const ChatEmptyState({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppLogo(size: 72, borderRadius: 18),
            SizedBox(height: 20),
            Text(
              AppConstants.emptyGreeting,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w600,
                color: AppColors.of(context).textPrimary,
                height: 1.35,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
