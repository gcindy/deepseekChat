import 'dart:convert';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/api_constants.dart';
import '../../../core/storage/hive_storage.dart';

class DeepSeekAuthException implements Exception {
  DeepSeekAuthException(this.message, {this.bizCode});

  final String message;
  final int? bizCode;

  @override
  String toString() => message;
}

class PlatformLoginResult {
  const PlatformLoginResult({
    required this.token,
    this.userId,
    this.displayName,
    this.avatarUrl,
    this.email,
    this.mobile,
    this.isMember = false,
  });

  final String token;
  final String? userId;
  final String? displayName;
  final String? avatarUrl;
  final String? email;
  final String? mobile;
  final bool isMember;
}

class PlatformUserProfile {
  const PlatformUserProfile({
    required this.id,
    required this.displayName,
    this.avatarUrl,
    this.email,
    this.mobile,
    this.isMember = false,
  });

  final String id;
  final String displayName;
  final String? avatarUrl;
  final String? email;
  final String? mobile;
  final bool isMember;
}

class PlatformWalletSummary {
  const PlatformWalletSummary({
    required this.balance,
    required this.currency,
    this.tokenEstimation,
  });

  final String balance;
  final String currency;
  final String? tokenEstimation;
}

/// DeepSeek Platform account APIs (not OpenAPI / API Key).
class DeepSeekAuthApi {
  DeepSeekAuthApi(this._dio);

  final Dio _dio;

  static const _browserUa =
      'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) '
      'AppleWebKit/537.36 (KHTML, like Gecko) '
      'Chrome/131.0.0.0 Safari/537.36';

  Map<String, String> _headers({String? token}) {
    return {
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      'User-Agent': _browserUa,
      'Origin': ApiConstants.platformBaseUrl,
      'Referer': '${ApiConstants.platformBaseUrl}/',
      'x-client-platform': 'web',
      'x-client-version': '1.0.0',
      'x-app-version': '1.0.0',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
  }

  /// Stable Base64 fingerprint persisted locally (platform rejects random UUIDs).
  String ensureDeviceId() {
    final existing =
        HiveStorage.settings.get(ApiConstants.hiveDeviceId) as String?;
    if (existing != null && existing.isNotEmpty) return existing;

    final random = Random.secure();
    final bytes = List<int>.generate(32, (_) => random.nextInt(256));
    final id = base64UrlEncode(bytes).replaceAll('=', '');
    HiveStorage.settings.put(ApiConstants.hiveDeviceId, id);
    return id;
  }

  Future<PlatformLoginResult> login({
    String? email,
    String? mobile,
    required String password,
    String areaCode = '',
  }) async {
    final mail = email?.trim() ?? '';
    final phone = (mobile ?? '').replaceAll(RegExp(r'\D'), '');
    if (password.trim().isEmpty) {
      throw DeepSeekAuthException('请输入密码');
    }
    if (mail.isEmpty && phone.isEmpty) {
      throw DeepSeekAuthException('请输入手机号或邮箱');
    }
    if (mail.isNotEmpty && !mail.contains('@')) {
      throw DeepSeekAuthException('邮箱格式不正确');
    }
    if (mail.isEmpty && phone.length != 11) {
      throw DeepSeekAuthException('请输入 11 位手机号');
    }

    // Platform currently requires credential_id plus email/mobile fields.
    final payload = <String, dynamic>{
      'credential_id': mail.isNotEmpty ? mail : phone,
      'email': mail,
      'mobile': mail.isNotEmpty ? '' : phone,
      'password': password,
      'area_code': mail.isNotEmpty ? '' : areaCode,
      'device_id': ensureDeviceId(),
      'os': 'web',
    };

    try {
      final response = await _dio.post<Map<String, dynamic>>(
        ApiConstants.platformLoginPath,
        data: payload,
        options: Options(
          headers: _headers(),
          validateStatus: (code) => code != null && code < 500,
        ),
      );

      if (response.statusCode == 403 || response.statusCode == 202) {
        throw DeepSeekAuthException('登录请求被平台风控拦截，请稍后重试或改用网页登录');
      }

      final body = response.data;
      if (body == null) {
        throw DeepSeekAuthException('登录失败：空响应');
      }

      final data = _asMap(body['data']);
      final bizCode = _asInt(data?['biz_code']) ?? _asInt(body['code']);
      final bizMsg =
          data?['biz_msg']?.toString() ??
          body['msg']?.toString() ??
          body['message']?.toString() ??
          '';

      if (bizCode == 2 || bizMsg.contains('PASSWORD_OR_USER_NAME_IS_WRONG')) {
        throw DeepSeekAuthException('账号或密码错误', bizCode: bizCode);
      }
      if (bizCode != null && bizCode != 0) {
        throw DeepSeekAuthException(
          _friendlyBizMsg(bizMsg, bizCode),
          bizCode: bizCode,
        );
      }

      final bizData = _asMap(data?['biz_data']) ?? data;
      final user = _asMap(bizData?['user']) ?? bizData;
      final token = user?['token']?.toString().trim() ?? '';
      if (token.isEmpty) {
        throw DeepSeekAuthException(bizMsg.isEmpty ? '登录失败：未返回 token' : bizMsg);
      }

      return PlatformLoginResult(
        token: token,
        userId: _firstString(user, const ['id', 'user_id', 'uid']),
        displayName: _pickDisplayName(
          user,
          fallbackEmail: mail,
          fallbackMobile: phone,
        ),
        avatarUrl: _firstString(user, const [
          'avatar',
          'avatar_url',
          'profile_image',
          'picture',
        ]),
        email:
            _firstString(user, const ['email']) ?? (mail.isEmpty ? null : mail),
        mobile:
            _firstString(user, const ['mobile', 'phone']) ??
            (phone.isEmpty ? null : phone),
        isMember: _detectMember(user),
      );
    } on DeepSeekAuthException {
      rethrow;
    } on DioException catch (e) {
      throw DeepSeekAuthException(_dioMessage(e));
    }
  }

  Future<PlatformUserProfile?> fetchCurrentUser(String token) async {
    try {
      final response = await _dio.get<Map<String, dynamic>>(
        ApiConstants.platformCurrentUserPath,
        options: Options(
          headers: _headers(token: token),
          validateStatus: (code) => code != null && code < 500,
        ),
      );
      if (response.statusCode != 200 || response.data == null) return null;

      final body = response.data!;
      final data = _asMap(body['data']);
      final bizCode = _asInt(data?['biz_code']) ?? _asInt(body['code']);
      if (bizCode != null && bizCode != 0) return null;

      final bizData = _asMap(data?['biz_data']) ?? data;
      // Platform returns the user object as biz_data (not always nested under
      // biz_data.user). Official clients read id / email / mobile / id_profile.
      final user = _asMap(bizData?['user']) ?? bizData;
      if (user == null) return null;

      final id = _firstString(user, const ['id', 'user_id', 'uid']) ?? '';
      final email = _firstString(user, const ['email']);
      final mobile = _firstString(user, const [
        'mobile',
        'mobile_number',
        'phone',
      ]);
      final idProfile = _asMap(user['id_profile']);
      final name = _pickDisplayName(
        user,
        idProfile: idProfile,
        fallbackEmail: email ?? '',
        fallbackMobile: mobile ?? '',
      );
      if (id.isEmpty && name == 'DeepSeek 用户') return null;

      return PlatformUserProfile(
        id: id.isEmpty ? name : id,
        displayName: name,
        avatarUrl: _firstString(idProfile, const ['picture', 'avatar']) ??
            _firstString(user, const [
              'avatar',
              'avatar_url',
              'profile_image',
              'picture',
            ]),
        email: email,
        mobile: mobile,
        isMember: _detectMember(user),
      );
    } on DioException {
      return null;
    }
  }

  Future<PlatformWalletSummary?> fetchWalletSummary(String token) async {
    try {
      final response = await _dio.get<Map<String, dynamic>>(
        ApiConstants.platformUserSummaryPath,
        options: Options(
          headers: _headers(token: token),
          validateStatus: (code) => code != null && code < 500,
        ),
      );
      if (response.statusCode != 200 || response.data == null) return null;

      final body = response.data!;
      final data = _asMap(body['data']);
      final bizCode = _asInt(data?['biz_code']) ?? _asInt(body['code']);
      if (bizCode != null && bizCode != 0) return null;

      final bizData = _asMap(data?['biz_data']) ?? data;
      if (bizData == null) return null;

      final wallets = bizData['normal_wallets'];
      if (wallets is! List || wallets.isEmpty) return null;
      final first = _asMap(wallets.first);
      if (first == null) return null;

      return PlatformWalletSummary(
        balance: _formatBalance(first['balance']?.toString() ?? '0'),
        currency: first['currency']?.toString() ?? 'CNY',
        tokenEstimation:
            first['token_estimation']?.toString() ??
            bizData['total_available_token_estimation']?.toString(),
      );
    } on DioException {
      return null;
    }
  }

  Future<void> logout(String token) async {
    try {
      await _dio.post<void>(
        ApiConstants.platformLogoutPath,
        options: Options(
          headers: _headers(token: token),
          validateStatus: (_) => true,
        ),
      );
    } catch (_) {
      // Best-effort remote logout.
    }
  }

  static String _friendlyBizMsg(String bizMsg, int? bizCode) {
    if (bizMsg.isEmpty) return '登录失败（$bizCode）';
    switch (bizMsg) {
      case 'PASSWORD_OR_USER_NAME_IS_WRONG':
        return '账号或密码错误';
      case 'USER_NOT_EXISTS':
        return '账号不存在';
      case 'TOO_MANY_REQUESTS':
        return '尝试过于频繁，请稍后再试';
      default:
        return bizMsg;
    }
  }

  static String _dioMessage(DioException e) {
    final status = e.response?.statusCode;
    if (status == 401 || status == 403) {
      return '登录失败，请检查账号密码或网络环境';
    }
    if (e.type == DioExceptionType.connectionTimeout ||
        e.type == DioExceptionType.receiveTimeout) {
      return '连接 DeepSeek 超时，请稍后重试';
    }
    if (e.type == DioExceptionType.connectionError) {
      return '无法连接 DeepSeek 平台，请检查网络';
    }
    return e.message?.isNotEmpty == true ? e.message! : '登录请求失败';
  }

  static Map<String, dynamic>? _asMap(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) return Map<String, dynamic>.from(value);
    return null;
  }

  static int? _asInt(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '');
  }

  static String? _firstString(Map<String, dynamic>? map, List<String> keys) {
    if (map == null) return null;
    for (final key in keys) {
      final value = map[key]?.toString().trim();
      if (value != null && value.isNotEmpty) return value;
    }
    return null;
  }

  /// Prefer platform `id_profile.name`, then nickname fields, then masked contact.
  /// Matches official harness projection: name = id_profile.name, contact = mobile|email.
  static String _pickDisplayName(
    Map<String, dynamic>? user, {
    Map<String, dynamic>? idProfile,
    String fallbackEmail = '',
    String fallbackMobile = '',
  }) {
    final profile = idProfile ?? _asMap(user?['id_profile']);
    final fromProfile = _firstString(profile, const ['name', 'nickname']);
    if (fromProfile != null) return fromProfile;

    final fromUser = _firstString(user, const [
      'nickname',
      'nick_name',
      'name',
      'username',
      'display_name',
    ]);
    if (fromUser != null) return fromUser;

    final mobile =
        _firstString(user, const ['mobile', 'mobile_number', 'phone']) ??
        fallbackMobile;
    final maskedMobile = _maskContact(mobile);
    if (maskedMobile != null) return maskedMobile;

    final email = _firstString(user, const ['email']) ?? fallbackEmail;
    if (email.isNotEmpty) {
      final at = email.indexOf('@');
      return at > 0 ? email.substring(0, at) : email;
    }

    return 'DeepSeek 用户';
  }

  static String? _maskContact(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final text = raw.trim();
    // Already masked by platform (e.g. 138****1234).
    if (text.contains('*')) return text;
    final digits = text.replaceAll(RegExp(r'\D'), '');
    if (digits.length >= 7) {
      return '${digits.substring(0, 3)}****${digits.substring(digits.length - 4)}';
    }
    return text;
  }

  /// Platform returns scientific notation like `0E-16` for empty wallets.
  static String _formatBalance(String raw) {
    final parsed = num.tryParse(raw);
    if (parsed == null) return raw;
    if (parsed == 0) return '0';
    final asFixed = parsed.toStringAsFixed(4);
    return asFixed.replaceFirst(RegExp(r'\.?0+$'), '');
  }

  static bool _detectMember(Map<String, dynamic>? user) {
    if (user == null) return false;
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

final deepSeekAuthApiProvider = Provider<DeepSeekAuthApi>((ref) {
  final dio = Dio(
    BaseOptions(
      baseUrl: ApiConstants.platformBaseUrl,
      connectTimeout: const Duration(seconds: 30),
      receiveTimeout: const Duration(seconds: 30),
    ),
  );
  return DeepSeekAuthApi(dio);
});
