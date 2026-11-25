import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../providers/settings_provider.dart';

/// Standalone appearance settings (theme), separate from API settings.
class AppearanceScreen extends ConsumerWidget {
  const AppearanceScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final preference = ref.watch(
      settingsProvider.select((s) => s.themePreference),
    );

    return Scaffold(
      backgroundColor: AppColors.of(context).background,
      appBar: AppBar(title: const Text('外观')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Text(
            '主题',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppColors.of(context).textSecondary,
            ),
          ),
          const SizedBox(height: 8),
          DecoratedBox(
            decoration: BoxDecoration(
              color: AppColors.of(context).sidebarBg,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.of(context).border),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '选择应用配色',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                      color: AppColors.of(context).textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '浅色、深色，或跟随系统外观自动切换',
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.35,
                      color: AppColors.of(context).textSecondary,
                    ),
                  ),
                  const SizedBox(height: 14),
                  for (final pref in AppThemePreference.values) ...[
                    if (pref != AppThemePreference.values.first)
                      const SizedBox(height: 8),
                    _ThemeOptionTile(
                      preference: pref,
                      selected: preference == pref,
                      onTap: () => ref
                          .read(settingsProvider.notifier)
                          .setThemePreference(pref),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ThemeOptionTile extends StatelessWidget {
  const _ThemeOptionTile({
    required this.preference,
    required this.selected,
    required this.onTap,
  });

  final AppThemePreference preference;
  final bool selected;
  final VoidCallback onTap;

  IconData get _icon => switch (preference) {
        AppThemePreference.system => Icons.brightness_auto_outlined,
        AppThemePreference.light => Icons.light_mode_outlined,
        AppThemePreference.dark => Icons.dark_mode_outlined,
      };

  String get _subtitle => switch (preference) {
        AppThemePreference.system => '与 macOS / iOS / Android 外观保持一致',
        AppThemePreference.light => '始终使用浅色界面',
        AppThemePreference.dark => '始终使用深色界面',
      };

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected
          ? AppColors.primary.withValues(alpha: AppColors.of(context).isDark ? 0.22 : 0.10)
          : AppColors.of(context).surface,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected ? AppColors.primary : AppColors.of(context).border,
            ),
          ),
          child: Row(
            children: [
              Icon(
                _icon,
                size: 22,
                color: selected ? AppColors.primary : AppColors.of(context).textSecondary,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      preference.label,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: AppColors.of(context).textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _subtitle,
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.3,
                        color: AppColors.of(context).textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (selected)
                const Icon(Icons.check_circle, size: 20, color: AppColors.primary)
              else
                Icon(
                  Icons.circle_outlined,
                  size: 20,
                  color: AppColors.of(context).border,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
