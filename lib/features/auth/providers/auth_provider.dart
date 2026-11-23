import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/api_constants.dart';
import '../../../core/storage/hive_storage.dart';
import '../models/bound_user.dart';
import '../services/deepseek_auth_api.dart';

class AuthNotifier extends Notifier<BoundUser?> {
  @override
  BoundUser? build() {
    final raw = HiveStorage.settings.get(ApiConstants.hiveBoundUser);
    if (raw is! String || raw.isEmpty) return null;
    try {
      final map = jsonDecode(raw);
      final user = map is Map<String, dynamic>
          ? BoundUser.fromJson(map)
          : map is Map
          ? BoundUser.fromJson(Map<String, dynamic>.from(map))
          : null;
      if (user == null || !_isValidSessionToken(user.token)) {
        // Drop demo / AppKit-null placeholders that used to look "logged in".
        Future.microtask(() => _persist(null));
        return null;
      }
      Future.microtask(refreshProfile);
      return user;
    } catch (_) {
      return null;
    }
  }

  /// Reject empty tokens and AppKit logged-out placeholders.
  static bool _isValidSessionToken(String token) {
    final text = token.trim();
    if (text.isEmpty || text == 'null' || text == 'undefined') return false;
    if (text.contains('"value":null') || text.contains('"value": null')) {
      return false;
    }
    if (text.startsWith('{')) {
      try {
        final parsed = jsonDecode(text);
        if (parsed is Map && parsed.containsKey('value')) {
          final value = parsed['value'];
          if (value == null) return false;
          final asText = value.toString().trim();
          return asText.isNotEmpty && asText != 'null';
        }
      } catch (_) {}
    }
    return true;
  }

  DeepSeekAuthApi get _api => ref.read(deepSeekAuthApiProvider);

  Future<void> _persist(BoundUser? user) async {
    if (user == null) {
      await HiveStorage.settings.delete(ApiConstants.hiveBoundUser);
    } else {
      await HiveStorage.settings.put(
        ApiConstants.hiveBoundUser,
        jsonEncode(user.toJson()),
      );
    }
    state = user;
  }

  /// Persist a session captured from the official platform WebView login.
  Future<BoundUser> loginWithPlatformSession({
    required String token,
    Map<String, dynamic>? rawUserInfo,
    LoginMethod method = LoginMethod.wechat,
  }) async {
    if (!_isValidSessionToken(token)) {
      throw StateError('未获取到有效登录凭证，请完成官方登录后再试');
    }

    final info = rawUserInfo ?? const <String, dynamic>{};
    final id =
        _firstString(info, const ['id', 'user_id', 'uid']) ??
        'ds_${token.hashCode.abs()}';
    final displayName = _pickDisplayName(info);
    final idProfile = info['id_profile'] is Map
        ? Map<String, dynamic>.from(info['id_profile'] as Map)
        : null;
    final avatar =
        _firstString(idProfile ?? const {}, const ['picture', 'avatar']) ??
        _firstString(info, const [
          'avatar',
          'avatar_url',
          'profile_image',
          'picture',
        ]);
    final mobile = _firstString(info, const [
      'mobile',
      'mobile_number',
      'phone',
    ]);
    final email = _firstString(info, const ['email']);
    final isMember = _detectMember(info);

    var user = BoundUser(
      id: id,
      displayName: displayName,
      loginMethod: method,
      token: token,
      avatarUrl: avatar,
      phone: mobile,
      email: email,
      isMember: isMember,
    );

    // Must verify against platform before treating the session as logged in.
    // Avoids AppKit null-placeholders / stale strings looking like success.
    final profile = await _api.fetchCurrentUser(token);
    if (profile == null) {
      throw StateError('登录凭证无效或已过期，请重新登录');
    }
    user = user.copyWith(
      id: profile.id.isNotEmpty ? profile.id : user.id,
      // Keep WebView nickname when API only returns the generic placeholder.
      displayName: _preferRealName(profile.displayName, user.displayName),
      avatarUrl: profile.avatarUrl ?? user.avatarUrl,
      phone: profile.mobile ?? user.phone,
      email: profile.email ?? user.email,
      isMember: profile.isMember || user.isMember,
    );
    final wallet = await _api.fetchWalletSummary(token);
    if (wallet != null) {
      user = user.copyWith(
        balance: wallet.balance,
        balanceCurrency: wallet.currency,
      );
    }
    await _persist(user);
    return user;
  }

  /// Password login kept as fallback (platform still exposes it).
  Future<BoundUser> loginWithPassword({
    String? email,
    String? mobile,
    required String password,
  }) async {
    final result = await _api.login(
      email: email,
      mobile: mobile,
      password: password,
    );

    final method = (email ?? '').trim().isNotEmpty
        ? LoginMethod.email
        : LoginMethod.phone;

    var user = BoundUser(
      id: result.userId?.isNotEmpty == true
          ? result.userId!
          : (result.mobile ?? result.email ?? result.displayName ?? 'user'),
      displayName: result.displayName?.isNotEmpty == true
          ? result.displayName!
          : 'DeepSeek 用户',
      loginMethod: method,
      token: result.token,
      avatarUrl: result.avatarUrl,
      phone: result.mobile,
      email: result.email,
      isMember: result.isMember,
    );

    await _persist(user);
    user = await _enrich(user) ?? user;
    await _persist(user);
    return user;
  }

  Future<BoundUser?> _enrich(BoundUser user) async {
    if (user.token.isEmpty) return user;

    final profile = await _api.fetchCurrentUser(user.token);
    final wallet = await _api.fetchWalletSummary(user.token);

    var next = user;
    if (profile != null) {
      next = next.copyWith(
        id: profile.id.isNotEmpty ? profile.id : next.id,
        displayName: _preferRealName(profile.displayName, next.displayName),
        avatarUrl: profile.avatarUrl ?? next.avatarUrl,
        phone: profile.mobile ?? next.phone,
        email: profile.email ?? next.email,
        isMember: profile.isMember || next.isMember,
      );
    }
    if (wallet != null) {
      next = next.copyWith(
        balance: wallet.balance,
        balanceCurrency: wallet.currency,
      );
    }
    return next;
  }

  Future<void> refreshProfile() async {
    final current = state;
    if (current == null || current.token.isEmpty) return;
    try {
      final enriched = await _enrich(current);
      if (enriched != null) await _persist(enriched);
    } catch (_) {}
  }

  Future<void> logout() async {
    final token = state?.token;
    if (token != null && token.isNotEmpty) {
      await _api.logout(token);
    }
    await _persist(null);
  }

  static String? _firstString(Map<String, dynamic> map, List<String> keys) {
    for (final key in keys) {
      final value = map[key]?.toString().trim();
      if (value != null && value.isNotEmpty && value != 'null') return value;
    }
    return null;
  }

  static String _preferRealName(String primary, String fallback) {
    if (!_isPlaceholderName(primary)) return primary;
    if (!_isPlaceholderName(fallback)) return fallback;
    return primary;
  }

  static bool _isPlaceholderName(String name) {
    final text = name.trim();
    return text.isEmpty || text == 'DeepSeek 用户' || text == '用户';
  }

  static String _pickDisplayName(Map<String, dynamic> user) {
    final idProfile = user['id_profile'];
    if (idProfile is Map) {
      final fromProfile = _firstString(Map<String, dynamic>.from(idProfile), const [
        'name',
        'nickname',
      ]);
      if (fromProfile != null) return fromProfile;
    }

    final fromUser = _firstString(user, const [
      'nickname',
      'nick_name',
      'name',
      'username',
      'display_name',
    ]);
    if (fromUser != null) return fromUser;

    final mobile = _firstString(user, const [
      'mobile',
      'mobile_number',
      'phone',
    ]);
    if (mobile != null) {
      if (mobile.contains('*')) return mobile;
      final digits = mobile.replaceAll(RegExp(r'\D'), '');
      if (digits.length >= 7) {
        return '${digits.substring(0, 3)}****${digits.substring(digits.length - 4)}';
      }
      return mobile;
    }

    final email = _firstString(user, const ['email']);
    if (email != null) {
      final at = email.indexOf('@');
      return at > 0 ? email.substring(0, at) : email;
    }
    return 'DeepSeek 用户';
  }

  static bool _detectMember(Map<String, dynamic> user) {
    for (final key in const [
      'is_member',
      'is_vip',
      'vip',
      'member',
      'is_pro',
      'pro',
    ]) {
      final value = user[key];
      if (value == true) return true;
      if (value is String &&
          (value.toLowerCase() == 'true' ||
              value.toLowerCase() == 'vip' ||
              value.toLowerCase() == 'member' ||
              value.toLowerCase() == 'pro')) {
        return true;
      }
      if (value is num && value > 0) return true;
    }
    final level = user['member_level'] ?? user['vip_level'] ?? user['level'];
    if (level is num && level > 0) return true;
    if (level is String && level.isNotEmpty && level != '0') return true;
    return false;
  }
}

final authProvider = NotifierProvider<AuthNotifier, BoundUser?>(
  AuthNotifier.new,
);
