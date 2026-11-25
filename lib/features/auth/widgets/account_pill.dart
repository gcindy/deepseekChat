import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../chat/providers/balance_provider.dart';
import '../../chat/screens/appearance_screen.dart';
import '../../chat/screens/cost_dashboard_screen.dart';
import '../../chat/screens/settings_screen.dart';
import '../models/bound_user.dart';
import '../providers/auth_provider.dart';
import 'login_sheet.dart';

/// Pill-shaped bound-account chip for the sidebar footer.
class AccountPill extends ConsumerWidget {
  const AccountPill({
    super.key,
    this.collapsed = false,
    this.closeDrawerFirst = false,
  });

  final bool collapsed;
  final bool closeDrawerFirst;

  BuildContext _hostContext(BuildContext context) {
    // Prefer root navigator overlay so sheets/routes survive drawer dismissal.
    final overlay = Navigator.of(context, rootNavigator: true).overlay;
    return overlay?.context ?? context;
  }

  void _maybeCloseDrawer(BuildContext context) {
    if (!closeDrawerFirst) return;
    final nav = Navigator.of(context);
    if (nav.canPop()) nav.pop();
  }

  Future<void> _openLogin(BuildContext context) async {
    final host = _hostContext(context);
    _maybeCloseDrawer(context);
    await showLoginSheet(host);
  }

  Future<void> _openSettings(BuildContext context) async {
    final host = _hostContext(context);
    _maybeCloseDrawer(context);
    await Navigator.of(
      host,
    ).push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen()));
  }

  Future<void> _openAppearance(BuildContext context) async {
    final host = _hostContext(context);
    _maybeCloseDrawer(context);
    await Navigator.of(
      host,
    ).push(MaterialPageRoute<void>(builder: (_) => const AppearanceScreen()));
  }

  Future<void> _openCostDashboard(BuildContext context) async {
    final host = _hostContext(context);
    _maybeCloseDrawer(context);
    await Navigator.of(host).push(
      MaterialPageRoute<void>(builder: (_) => const CostDashboardScreen()),
    );
  }

  Future<void> _confirmLogout(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('退出登录'),
        content: const Text('确定退出当前绑定账户？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('退出'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await ref.read(authProvider.notifier).logout();
    }
  }

  void _showGuestMenu(BuildContext context, Offset globalPosition) {
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        globalPosition & const Size(1, 1),
        Offset.zero & overlay.size,
      ),
      items: const [
        PopupMenuItem(value: 'cost', child: Text('成本明细')),
        PopupMenuItem(value: 'login', child: Text('登录账户')),
      ],
    ).then((value) async {
      if (!context.mounted || value == null) return;
      switch (value) {
        case 'cost':
          await _openCostDashboard(context);
        case 'login':
          await _openLogin(context);
      }
    });
  }

  void _showAccountMenu(
    BuildContext context,
    WidgetRef ref,
    BoundUser user,
    Offset globalPosition,
  ) {
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        globalPosition & const Size(1, 1),
        Offset.zero & overlay.size,
      ),
      items: [
        const PopupMenuItem(value: 'refresh', child: Text('刷新资料')),
        const PopupMenuItem(value: 'cost', child: Text('成本明细')),
        const PopupMenuItem(value: 'appearance', child: Text('外观')),
        const PopupMenuItem(value: 'settings', child: Text('API 设置')),
        const PopupMenuDivider(),
        const PopupMenuItem(value: 'logout', child: Text('退出登录')),
      ],
    ).then((value) async {
      if (!context.mounted || value == null) return;
      switch (value) {
        case 'refresh':
          await ref.read(authProvider.notifier).refreshProfile();
        case 'cost':
          await _openCostDashboard(context);
        case 'appearance':
          await _openAppearance(context);
        case 'settings':
          await _openSettings(context);
        case 'logout':
          await _confirmLogout(context, ref);
      }
    });
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authProvider);
    final apiBalance = ref.watch(balanceProvider).asData?.value?.primary;
    final status = _accountStatus(
      user: user,
      apiBalance: apiBalance?.totalBalance,
      apiCurrency: apiBalance?.currency,
    );

    if (collapsed) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        // Center loosens stretch constraints so the avatar stays square.
        child: Center(
          child: Tooltip(
            message: user == null ? '个人' : _tooltipFor(user, status),
            child: Builder(
              builder: (btnContext) {
                return InkWell(
                  onTap: () {
                    final box = btnContext.findRenderObject() as RenderBox;
                    final pos = box.localToGlobal(
                      Offset(box.size.width / 2, box.size.height),
                    );
                    if (user == null) {
                      _showGuestMenu(context, pos);
                      return;
                    }
                    _showAccountMenu(context, ref, user, pos);
                  },
                  borderRadius: BorderRadius.circular(20),
                  child: _Avatar(user: user, size: 32),
                );
              },
            ),
          ),
        ),
      );
    }

    if (user == null) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
        child: Material(
          color: AppColors.of(context).surface,
          borderRadius: BorderRadius.circular(999),
          child: Builder(
            builder: (btnContext) {
              return InkWell(
                onTap: () {
                  final box = btnContext.findRenderObject() as RenderBox;
                  final pos = box.localToGlobal(
                    Offset(box.size.width / 2, box.size.height),
                  );
                  _showGuestMenu(context, pos);
                },
                borderRadius: BorderRadius.circular(999),
                child: Container(
                  height: 48,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: AppColors.of(context).border),
                  ),
                  child: Row(
                    children: [
                      _Avatar(user: null, size: 32),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          '个人',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                            color: AppColors.of(context).textPrimary,
                          ),
                        ),
                      ),
                      Icon(
                        Icons.more_horiz,
                        size: 18,
                        color: AppColors.of(context).textSecondary,
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Material(
        color: AppColors.of(context).surface,
        borderRadius: BorderRadius.circular(999),
        elevation: 0,
        child: Container(
          height: 48,
          padding: const EdgeInsets.only(left: 8, right: 4),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: AppColors.of(context).border),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(
                  alpha: AppColors.of(context).isDark ? 0.35 : 0.04,
                ),
                blurRadius: 8,
                offset: const Offset(0, 1),
              ),
            ],
          ),
          child: Row(
            children: [
              _Avatar(user: user, size: 32),
              const SizedBox(width: 10),
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        user.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: AppColors.of(context).textPrimary,
                        ),
                      ),
                    ),
                    if (status.badge != null) ...[
                      const SizedBox(width: 6),
                      status.badge!,
                    ],
                  ],
                ),
              ),
              Builder(
                builder: (btnContext) {
                  return IconButton(
                    tooltip: '更多',
                    visualDensity: VisualDensity.compact,
                    onPressed: () {
                      final box = btnContext.findRenderObject() as RenderBox;
                      final pos = box.localToGlobal(
                        Offset(box.size.width, box.size.height),
                      );
                      _showAccountMenu(context, ref, user, pos);
                    },
                    icon: Icon(
                      Icons.more_horiz,
                      size: 20,
                      color: AppColors.of(context).textSecondary,
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AccountStatus {
  const _AccountStatus({this.badge, this.tooltipExtra});

  final Widget? badge;
  final String? tooltipExtra;
}

/// DeepSeek has no official VIP. Prefer API 余额 chip (same as Settings);
/// keep gold「会员」only when platform explicitly marks the account.
_AccountStatus _accountStatus({
  required BoundUser? user,
  String? apiBalance,
  String? apiCurrency,
}) {
  if (user == null) return const _AccountStatus();
  if (user.isMember) {
    return const _AccountStatus(
      badge: _MemberBadge(),
      tooltipExtra: '会员',
    );
  }

  final fromApi = _formatMoney(apiBalance);
  if (fromApi != null) {
    final currency = apiCurrency ?? 'CNY';
    final symbol = currency.toUpperCase() == 'USD' ? '\$' : '¥';
    return _AccountStatus(
      badge: _BalanceBadge(balance: fromApi, currency: currency),
      tooltipExtra: '余额 $symbol$fromApi',
    );
  }

  final fromPlatform = _formatMoney(user.balance);
  if (fromPlatform != null) {
    final currency = user.balanceCurrency ?? 'CNY';
    final symbol = currency.toUpperCase() == 'USD' ? '\$' : '¥';
    return _AccountStatus(
      badge: _BalanceBadge(balance: fromPlatform, currency: currency),
      tooltipExtra: '余额 $symbol$fromPlatform',
    );
  }
  return const _AccountStatus();
}

String? _formatMoney(String? raw) {
  if (raw == null || raw.trim().isEmpty) return null;
  final parsed = num.tryParse(raw.trim());
  if (parsed == null) return raw.trim();
  if (parsed == 0) return '0';
  var text = parsed.toStringAsFixed(2);
  text = text.replaceFirst(RegExp(r'0+$'), '');
  text = text.replaceFirst(RegExp(r'\.$'), '');
  return text;
}

String _tooltipFor(BoundUser user, _AccountStatus status) {
  final parts = <String>[user.displayName];
  if (status.tooltipExtra != null) parts.add(status.tooltipExtra!);
  return parts.join(' · ');
}

class _MemberBadge extends StatelessWidget {
  const _MemberBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFFE8C36A), Color(0xFFD4A017)],
        ),
        borderRadius: BorderRadius.circular(999),
      ),
      child: const Text(
        '会员',
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: Color(0xFF4A3200),
          height: 1.1,
        ),
      ),
    );
  }
}

class _BalanceBadge extends StatelessWidget {
  const _BalanceBadge({required this.balance, required this.currency});

  final String balance;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final symbol = currency.toUpperCase() == 'USD' ? '\$' : '¥';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: const Color(0xFFE8F1FF),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        '$symbol$balance',
        style: const TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: AppColors.primary,
          height: 1.1,
        ),
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.user, required this.size});

  final BoundUser? user;
  final double size;

  @override
  Widget build(BuildContext context) {
    final borderColor = user?.isMember == true
        ? const Color(0xFFD4A017)
        : AppColors.of(context).border;

    final url = user?.avatarUrl;
    final Widget child = url != null && url.isNotEmpty
        ? Image.network(
            url,
            width: size,
            height: size,
            fit: BoxFit.cover,
            alignment: Alignment.center,
            errorBuilder: (_, _, _) => _InitialsAvatar(user: user, size: size),
          )
        : _InitialsAvatar(user: user, size: size);

    return SizedBox(
      width: size,
      height: size,
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: borderColor,
            width: user?.isMember == true ? 1.5 : 1,
          ),
        ),
        child: ClipOval(child: child),
      ),
    );
  }
}

class _InitialsAvatar extends StatelessWidget {
  const _InitialsAvatar({required this.user, required this.size});

  final BoundUser? user;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (user == null) {
      return CircleAvatar(
        radius: size / 2,
        backgroundColor: AppColors.of(context).inputFill,
        child: Icon(
          Icons.person_outline,
          size: size * 0.55,
          color: AppColors.of(context).textSecondary,
        ),
      );
    }

    final name = user!.displayName.trim();
    final initial = name.isEmpty ? '?' : String.fromCharCode(name.runes.first);
    final hue = (name.hashCode.abs() % 360).toDouble();
    final bg = HSLColor.fromAHSL(1, hue, 0.45, 0.55).toColor();

    return CircleAvatar(
      radius: size / 2,
      backgroundColor: bg,
      child: Text(
        initial,
        style: TextStyle(
          fontSize: size * 0.42,
          fontWeight: FontWeight.w700,
          color: Colors.white,
        ),
      ),
    );
  }
}
