import 'api_response.dart';

class LoginRequest {
  const LoginRequest({
    required this.username,
    required this.password,
  });

  final String username;
  final String password;

  Map<String, dynamic> toJson() => {
        'username': username,
        'password': password,
      };
}

class LoginResponseData {
  const LoginResponseData({
    required this.accountId,
    required this.username,
    required this.accessToken,
  });

  final String accountId;
  final String username;
  final String accessToken;

  static LoginResponseData? tryFromDynamic(dynamic raw) {
    final map = JsonParse.asMap(raw);
    if (map == null) return null;
    final token = JsonParse.asString(map['access_token']);
    if (token.isEmpty) return null;
    return LoginResponseData(
      accountId: JsonParse.asString(map['account_id']),
      username: JsonParse.asString(map['username']),
      accessToken: token,
    );
  }
}
