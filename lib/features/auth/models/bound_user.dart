enum LoginMethod { phone, email, wechat }

/// Persisted DeepSeek Platform session (token + profile snapshot).
class BoundUser {
  const BoundUser({
    required this.id,
    required this.displayName,
    required this.loginMethod,
    required this.token,
    this.avatarUrl,
    this.phone,
    this.email,
    this.isMember = false,
    this.balance,
    this.balanceCurrency,
  });

  final String id;
  final String displayName;
  final LoginMethod loginMethod;
  final String token;
  final String? avatarUrl;
  final String? phone;
  final String? email;
  final bool isMember;
  final String? balance;
  final String? balanceCurrency;

  BoundUser copyWith({
    String? id,
    String? displayName,
    LoginMethod? loginMethod,
    String? token,
    String? avatarUrl,
    String? phone,
    String? email,
    bool? isMember,
    String? balance,
    String? balanceCurrency,
    bool clearAvatar = false,
    bool clearBalance = false,
  }) {
    return BoundUser(
      id: id ?? this.id,
      displayName: displayName ?? this.displayName,
      loginMethod: loginMethod ?? this.loginMethod,
      token: token ?? this.token,
      avatarUrl: clearAvatar ? null : (avatarUrl ?? this.avatarUrl),
      phone: phone ?? this.phone,
      email: email ?? this.email,
      isMember: isMember ?? this.isMember,
      balance: clearBalance ? null : (balance ?? this.balance),
      balanceCurrency:
          clearBalance ? null : (balanceCurrency ?? this.balanceCurrency),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'displayName': displayName,
        'loginMethod': loginMethod.name,
        'token': token,
        'avatarUrl': avatarUrl,
        'phone': phone,
        'email': email,
        'isMember': isMember,
        'balance': balance,
        'balanceCurrency': balanceCurrency,
      };

  factory BoundUser.fromJson(Map<String, dynamic> json) {
    final methodRaw = json['loginMethod']?.toString() ?? 'phone';
    final method = LoginMethod.values.firstWhere(
      (m) => m.name == methodRaw,
      orElse: () => LoginMethod.phone,
    );
    return BoundUser(
      id: json['id']?.toString() ?? '',
      displayName: json['displayName']?.toString() ?? 'DeepSeek 用户',
      loginMethod: method,
      token: json['token']?.toString() ?? '',
      avatarUrl: json['avatarUrl']?.toString(),
      phone: json['phone']?.toString(),
      email: json['email']?.toString(),
      isMember: json['isMember'] == true,
      balance: json['balance']?.toString(),
      balanceCurrency: json['balanceCurrency']?.toString(),
    );
  }
}
