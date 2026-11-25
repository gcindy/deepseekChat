import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../../core/constants/api_constants.dart';
import '../../../core/theme/app_theme.dart';

class PlatformSessionCapture {
  const PlatformSessionCapture({required this.token, this.rawUserInfo});

  final String token;
  final Map<String, dynamic>? rawUserInfo;
}

/// Official platform.deepseek.com/sign_in inside a WebView.
///
/// Shows phone/email verification-code login + WeChat quick login (WxLogin).
/// Clears prior session first so an already-logged-in browser does not jump to
/// the "绑定邮箱" modal.
class PlatformLoginWebView extends StatefulWidget {
  const PlatformLoginWebView({
    super.key,
    required this.onCaptured,
    this.initialMode = PlatformLoginMode.full,
  });

  final ValueChanged<PlatformSessionCapture> onCaptured;
  final PlatformLoginMode initialMode;

  @override
  State<PlatformLoginWebView> createState() => _PlatformLoginWebViewState();
}

enum PlatformLoginMode {
  /// Full official sign-in (验证码 + 微信).
  full,

  /// Focus WeChat panel by loading WxLogin qrconnect (快捷登录 / 扫码).
  wechat,
}

class _PlatformLoginWebViewState extends State<PlatformLoginWebView> {
  late final WebViewController _controller;
  var _loading = true;
  var _ready = false;
  var _capturing = false;
  String? _status;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (_) {
            if (mounted) setState(() => _loading = true);
          },
          onPageFinished: (url) async {
            if (!mounted) return;
            setState(() {
              _loading = false;
              _status = null;
            });
            await _maybeCapture(url);
          },
          onNavigationRequest: (request) {
            final url = request.url;
            // Allow WeChat OAuth + platform hosts only.
            if (url.startsWith('https://platform.deepseek.com') ||
                url.startsWith('https://open.weixin.qq.com') ||
                url.startsWith('https://res.wx.qq.com') ||
                url.startsWith('https://fe-static.deepseek.com') ||
                url.startsWith('https://castatic.fengkongcloud') ||
                url.startsWith('https://captcha') ||
                url.startsWith('about:blank')) {
              return NavigationDecision.navigate;
            }
            return NavigationDecision.navigate;
          },
        ),
      );

    // macOS WKWebView does not implement setOpaque / backgroundColor yet.
    // Calling setBackgroundColor throws: UnimplementedError: opaque is not
    // implemented on macOS.
    if (defaultTargetPlatform != TargetPlatform.macOS) {
      _controller.setBackgroundColor(AppColors.of(context).background);
    }

    _bootstrap();
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  String get _startUrl {
    if (widget.initialMode == PlatformLoginMode.wechat) {
      final redirect = Uri.encodeComponent(
        '${ApiConstants.platformBaseUrl}${ApiConstants.platformWechatCallbackPath}',
      );
      final state = Uri.encodeComponent(
        jsonEncode({'client_platform': 'web', 'client_version': '1.0.1'}),
      );
      return 'https://open.weixin.qq.com/connect/qrconnect'
          '?appid=${ApiConstants.platformWechatAppId}'
          '&scope=snsapi_login'
          '&redirect_uri=$redirect'
          '&state=$state'
          '&login_type=jssdk'
          '&self_redirect=false'
          '&stylelite=1'
          '&fast_login=1'
          '&color_scheme=light';
    }
    return ApiConstants.platformSignInUrl;
  }

  Future<void> _bootstrap() async {
    setState(() {
      _status = '正在准备干净的登录环境…';
      _loading = true;
      _ready = false;
    });
    try {
      await WebViewCookieManager().clearCookies().timeout(
        const Duration(seconds: 5),
      );
    } catch (_) {
      // Some platforms may not support cookie clearing.
    }
    try {
      await _controller.clearLocalStorage().timeout(const Duration(seconds: 5));
    } catch (_) {}

    try {
      await _controller
          .loadRequest(Uri.parse(_startUrl))
          .timeout(const Duration(seconds: 20));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _status = '登录页加载失败（WebView 原生通道不可用）。请完全退出后重新运行应用，不要只用热重载。\n$e';
      });
      return;
    }

    _ready = true;
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(seconds: 1), (_) {
      _maybeCapture(null);
    });
    if (mounted) {
      setState(() {
        _status = widget.initialMode == PlatformLoginMode.wechat
            ? '请使用微信快捷登录或扫码'
            : '请使用手机号验证码或微信登录';
      });
    }
  }

  Future<void> _maybeCapture(String? url) async {
    if (!_ready || _capturing || !mounted) return;
    _capturing = true;
    try {
      final raw = await _controller.runJavaScriptReturningResult(r'''
(function () {
  try {
    function fromCookie(name) {
      var m = document.cookie.match(new RegExp('(?:^|; )' + name + '=([^;]*)'));
      return m ? decodeURIComponent(m[1]) : null;
    }
    // AppKit persists as {"value":...,"__version":"0"}; unwrap null/empty.
    function unwrap(raw) {
      if (raw == null || raw === '' || raw === 'null' || raw === 'undefined') {
        return null;
      }
      try {
        var parsed = JSON.parse(raw);
        if (parsed && typeof parsed === 'object' && 'value' in parsed) {
          var v = parsed.value;
          if (v == null || v === '' || v === 'null') return null;
          return typeof v === 'string' ? v : JSON.stringify(v);
        }
      } catch (e) {}
      return raw;
    }
    var token = unwrap(localStorage.getItem('userToken')) ||
      unwrap(fromCookie('userToken'));
    var info = unwrap(localStorage.getItem('__appKit_userInfo')) ||
      unwrap(localStorage.getItem('userInfo')) ||
      unwrap(localStorage.getItem('__appKit_user'));
    return JSON.stringify({
      token: token,
      info: info,
      href: location.href
    });
  } catch (e) {
    return JSON.stringify({ token: null, info: null, error: String(e) });
  }
})()
''');
      final decoded = _decodeJsResult(raw);
      if (decoded == null) return;

      var token = _normalizeSessionToken(decoded['token']);
      final href = decoded['href']?.toString() ?? url ?? '';

      // Not logged in yet — keep polling. Do NOT treat AppKit placeholders
      // like {"value":null,"__version":"0"} as a successful session.
      if (token == null) {
        if (href.contains('/oauth/wechat/callback') ||
            href.contains('/usage') ||
            href.contains('/api_keys')) {
          return;
        }
        return;
      }

      Map<String, dynamic>? infoMap;
      final infoRaw = decoded['info'];
      if (infoRaw is String && infoRaw.isNotEmpty && infoRaw != 'null') {
        try {
          final parsed = jsonDecode(_unwrapQuoted(infoRaw) ?? infoRaw);
          if (parsed is Map<String, dynamic>) {
            infoMap = _unwrapAppKitMap(parsed);
          } else if (parsed is Map) {
            infoMap = _unwrapAppKitMap(Map<String, dynamic>.from(parsed));
          }
        } catch (_) {}
      } else if (infoRaw is Map) {
        infoMap = _unwrapAppKitMap(Map<String, dynamic>.from(infoRaw));
      }

      _poll?.cancel();
      widget.onCaptured(
        PlatformSessionCapture(token: token, rawUserInfo: infoMap),
      );
    } catch (_) {
      // Keep polling.
    } finally {
      _capturing = false;
    }
  }

  /// Accept only a real session token; reject AppKit null placeholders.
  static String? _normalizeSessionToken(dynamic raw) {
    if (raw == null) return null;
    var text = _unwrapQuoted(raw.toString())?.trim();
    if (text == null || text.isEmpty || text == 'null' || text == 'undefined') {
      return null;
    }

    // AppKit shape: {"value":null,"__version":"0"} or {"value":"<jwt>",...}
    if (text.startsWith('{')) {
      try {
        final parsed = jsonDecode(text);
        if (parsed is Map) {
          if (parsed.containsKey('value')) {
            final value = parsed['value'];
            if (value == null) return null;
            final asText = value.toString().trim();
            if (asText.isEmpty || asText == 'null') return null;
            // Nested AppKit wrapper.
            if (asText.startsWith('{') && asText.contains('"value"')) {
              return _normalizeSessionToken(asText);
            }
            return asText;
          }
        }
      } catch (_) {
        // Fall through — may be an opaque token that happens to start with '{'.
      }
    }

    // Guard against leftover demo / placeholder payloads.
    if (text.contains('"value":null') || text.contains('"value": null')) {
      return null;
    }
    return text;
  }

  static Map<String, dynamic>? _unwrapAppKitMap(Map<String, dynamic> map) {
    if (map.containsKey('value')) {
      final value = map['value'];
      if (value == null) return null;
      if (value is Map<String, dynamic>) return value;
      if (value is Map) return Map<String, dynamic>.from(value);
      if (value is String && value.isNotEmpty && value != 'null') {
        try {
          final parsed = jsonDecode(value);
          if (parsed is Map<String, dynamic>) return parsed;
          if (parsed is Map) return Map<String, dynamic>.from(parsed);
        } catch (_) {}
      }
      return null;
    }
    return map;
  }

  static dynamic _decodeJsResult(Object raw) {
    if (raw is Map) return Map<String, dynamic>.from(raw);
    var text = raw.toString().trim();
    if (text == 'null' || text.isEmpty) return null;
    // WKWebView may wrap JSON in extra quotes.
    text = _unwrapQuoted(text) ?? text;
    try {
      final parsed = jsonDecode(text);
      if (parsed is Map<String, dynamic>) return parsed;
      if (parsed is Map) return Map<String, dynamic>.from(parsed);
      if (parsed is String) {
        final nested = jsonDecode(parsed);
        if (nested is Map<String, dynamic>) return nested;
        if (nested is Map) return Map<String, dynamic>.from(nested);
      }
    } catch (_) {}
    return null;
  }

  static String? _unwrapQuoted(String? value) {
    if (value == null) return null;
    var text = value.trim();
    if (text.length >= 2 &&
        ((text.startsWith('"') && text.endsWith('"')) ||
            (text.startsWith("'") && text.endsWith("'")))) {
      text = text.substring(1, text.length - 1);
      text = text.replaceAll(r'\"', '"').replaceAll(r"\'", "'");
    }
    return text;
  }

  @override
  Widget build(BuildContext context) {
    if (kIsWeb) {
      return const Center(
        child: Text('Web 端请直接打开 platform.deepseek.com/sign_in'),
      );
    }

    return Stack(
      children: [
        WebViewWidget(controller: _controller),
        if (_loading)
          ColoredBox(
            color: AppColors.of(context).background.withValues(alpha: 0.72),
            child: const Center(child: CircularProgressIndicator(strokeWidth: 2)),
          ),
        if (_status != null)
          Positioned(
            left: 12,
            right: 12,
            bottom: 12,
            child: Material(
              color: AppColors.of(context).surface,
              elevation: 2,
              borderRadius: BorderRadius.circular(10),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.info_outline,
                      size: 16,
                      color: AppColors.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _status!,
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.of(context).textSecondary,
                        ),
                      ),
                    ),
                    TextButton(onPressed: _bootstrap, child: const Text('重置')),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
