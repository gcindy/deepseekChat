import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../models/bound_user.dart';
import '../providers/auth_provider.dart';
import 'platform_login_webview.dart';

/// DeepSeek Platform login: verification-code + WeChat (official sign_in / WxLogin).
Future<void> showLoginSheet(BuildContext context) {
  final width = MediaQuery.sizeOf(context).width;
  final height = MediaQuery.sizeOf(context).height;
  if (width >= 720) {
    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        child: SizedBox(
          width: 900,
          height: (height * 0.85).clamp(560.0, 760.0),
          child: const _LoginBody(asDialog: true),
        ),
      ),
    );
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    enableDrag: false,
    backgroundColor: AppColors.of(context).surface,
    builder: (context) {
      return SizedBox(
        height: height * 0.92,
        child: const _LoginBody(asDialog: false),
      );
    },
  );
}

class _LoginBody extends ConsumerStatefulWidget {
  const _LoginBody({required this.asDialog});

  final bool asDialog;

  @override
  ConsumerState<_LoginBody> createState() => _LoginBodyState();
}

class _LoginBodyState extends ConsumerState<_LoginBody>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  var _busy = false;
  String? _error;
  var _webViewKey = 0;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 2, vsync: this);
    _tabs.addListener(() {
      if (_tabs.indexIsChanging) return;
      // Rebuild WebView so each tab starts from a clean session.
      setState(() => _webViewKey++);
    });
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  PlatformLoginMode get _mode =>
      _tabs.index == 1 ? PlatformLoginMode.wechat : PlatformLoginMode.full;

  LoginMethod get _method =>
      _tabs.index == 1 ? LoginMethod.wechat : LoginMethod.phone;

  Future<void> _onCaptured(PlatformSessionCapture session) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(authProvider.notifier)
          .loginWithPlatformSession(
            token: session.token,
            rawUserInfo: session.rawUserInfo,
            method: _method,
          );
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final webViewSupported =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.iOS ||
            defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.macOS);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(20, widget.asDialog ? 16 : 8, 8, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '登录 DeepSeek 账户',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: AppColors.of(context).textPrimary,
                  ),
                ),
              ),
              IconButton(
                tooltip: '关闭',
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close, size: 20),
              ),
            ],
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: Text(
            '验证码登录走官方短信/邮箱验证码；微信登录嵌入官方 WxLogin 快捷登录（避免已登录态跳到「绑定邮箱」）',
            style: TextStyle(fontSize: 13, color: AppColors.of(context).textSecondary),
          ),
        ),
        TabBar(
          controller: _tabs,
          labelColor: AppColors.primary,
          unselectedLabelColor: AppColors.of(context).textSecondary,
          indicatorColor: AppColors.primary,
          tabs: const [
            Tab(text: '验证码登录'),
            Tab(text: '微信登录'),
          ],
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
            child: Text(
              _error!,
              style: const TextStyle(color: Color(0xFFD14343), fontSize: 13),
            ),
          ),
        Expanded(
          child: webViewSupported
              ? PlatformLoginWebView(
                  key: ValueKey('login-webview-$_webViewKey-${_mode.name}'),
                  initialMode: _mode,
                  onCaptured: _onCaptured,
                )
              : Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      '当前桌面平台暂未内嵌 WebView。\n请在 macOS / iOS / Android 上使用验证码或微信登录。',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: AppColors.of(context).textSecondary),
                    ),
                  ),
                ),
        ),
        if (_busy) const LinearProgressIndicator(minHeight: 2),
      ],
    );
  }
}
