import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

import 'github_auth.dart';

export 'github_auth.dart'
    show GitHubAuthException, GitHubCredentials, GitHubDeviceCode;

/// The caller confirms the account before storing the inherited credentials.
class GitHubDeviceSession extends GitHubCredentials {
  const GitHubDeviceSession({
    required this.login,
    required this.userId,
    required super.token,
    super.refreshToken,
    super.expiresAt,
  });

  final String login;
  final int userId;
}

/// Public GitHub App device client. Never sends credentials to a redirect or
/// communicates an account's identity before checking the issued token.
class GitHubDeviceFlow extends GitHubAuth {
  GitHubDeviceFlow({
    required super.client,
    super.clientId,
    super.wait,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  static const verificationUrl = 'https://github.com/login/device';
  static const _tokenPath = '/login/oauth/access_token';
  static const _invalid = GitHubAuthException(
    'GitHub returned an invalid sign-in response.',
  );
  static const _expired = GitHubAuthException(
    'The GitHub sign-in code expired. Try again.',
  );
  static const _reconnect = GitHubAuthException(
    'GitHub access expired. Sign in again.',
  );
  static const _limited = GitHubAuthException(
    'GitHub sign-in is rate limited. Try again later.',
  );

  final DateTime Function() _now;
  DateTime? _retryAt;

  @override
  bool get configured => RegExp(r'^[A-Za-z0-9._-]{1,128}$').hasMatch(clientId);

  @override
  Future<GitHubDeviceCode> start() async {
    final data = await _post('/login/device/code', const {});
    _checkError(data);
    final device = data['device_code'], user = data['user_code'];
    if (data['verification_uri'] != verificationUrl ||
        device is! String ||
        !RegExp(r'^[A-Za-z0-9._-]{1,256}$').hasMatch(device) ||
        user is! String ||
        !RegExp(r'^[A-Z0-9]{4}-[A-Z0-9]{4}$').hasMatch(user)) {
      throw _invalid;
    }
    return GitHubDeviceCode(
      deviceCode: device,
      userCode: user,
      verificationUrl: verificationUrl,
      expiresAt: _now().add(_duration(data['expires_in'])),
      interval: _duration(data['interval'] ?? 5),
    );
  }

  @override
  Future<GitHubDeviceSession?> poll(
    GitHubDeviceCode code, {
    required bool Function() cancelled,
  }) async {
    if (code.verificationUrl != verificationUrl ||
        code.interval < const Duration(seconds: 1)) {
      throw _invalid;
    }
    var interval = code.interval;
    try {
      while (!cancelled()) {
        final remaining = code.expiresAt.difference(_now());
        if (remaining <= Duration.zero) throw _expired;
        await wait(remaining < interval ? remaining : interval);
        if (cancelled()) return null;
        if (!_now().isBefore(code.expiresAt)) throw _expired;
        final data = await _post(_tokenPath, {
          'device_code': code.deviceCode,
          'grant_type': 'urn:ietf:params:oauth:grant-type:device_code',
        });
        if (cancelled()) return null;
        if (!_now().isBefore(code.expiresAt)) throw _expired;
        if (data['error'] == 'authorization_pending') continue;
        if (data['error'] == 'slow_down') {
          final minimum = interval.inSeconds + 5;
          interval = Duration(
            seconds: max(
              minimum,
              _duration(data['interval'] ?? minimum).inSeconds,
            ),
          );
          continue;
        }

        final credentials = _credentials(data);
        final request = http.Request(
          'GET',
          Uri.https('api.github.com', '/user'),
        )..headers['Authorization'] = 'Bearer ${credentials.token}';
        final profile = await _send(request);
        if (cancelled()) return null;
        if (!_now().isBefore(code.expiresAt)) throw _expired;
        final login = profile['login'], id = profile['id'];
        if (login is! String ||
            !RegExp(r'^[A-Za-z0-9][A-Za-z0-9_-]{0,99}$').hasMatch(login) ||
            id is! int ||
            id <= 0) {
          throw _invalid;
        }
        return GitHubDeviceSession(
          login: login,
          userId: id,
          token: credentials.token,
          refreshToken: credentials.refreshToken,
          expiresAt: credentials.expiresAt,
        );
      }
      return null;
    } on GitHubAuthException {
      if (cancelled()) return null;
      rethrow;
    }
  }

  // Device-flow credentials are explicitly exempt from the client secret.
  // https://docs.github.com/en/apps/creating-github-apps/authenticating-with-a-github-app/refreshing-user-access-tokens
  @override
  Future<GitHubCredentials> refresh(GitHubCredentials credentials) async {
    final refresh = credentials.refreshToken;
    if (!_validToken(refresh, 'ghr_') ||
        !_validToken(credentials.token, 'ghu_')) {
      throw _reconnect;
    }
    return _credentials(
      await _post(_tokenPath, {
        'grant_type': 'refresh_token',
        'refresh_token': refresh!,
      }),
    );
  }

  Future<Map<String, dynamic>> _post(String path, Map<String, String> fields) {
    if (!configured) {
      throw const GitHubAuthException(
        'GitHub sign-in is not configured correctly.',
      );
    }
    return _send(
      http.Request('POST', Uri.https('github.com', path))
        ..bodyFields = {'client_id': clientId, ...fields},
    );
  }

  Future<Map<String, dynamic>> _send(http.Request request) async {
    if (_retryAt != null && _now().isBefore(_retryAt!)) throw _limited;
    request
      ..followRedirects = false
      ..headers['Accept'] = 'application/json';
    try {
      final response = await client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 20));
      final status = response.statusCode;
      if (status == 429 ||
          (status == 403 &&
              (response.headers.containsKey('retry-after') ||
                  response.headers['x-ratelimit-remaining'] == '0'))) {
        final now = _now();
        final retry = int.tryParse(response.headers['retry-after'] ?? '');
        final reset = int.tryParse(response.headers['x-ratelimit-reset'] ?? '');
        final seconds =
            retry ??
            (reset == null ? 60 : reset - now.millisecondsSinceEpoch ~/ 1000);
        _retryAt = now.add(Duration(seconds: seconds.clamp(1, 86400)));
        throw _limited;
      }
      if (status != 200) {
        throw const GitHubAuthException(
          'GitHub sign-in is unavailable. Try again later.',
        );
      }
      final data = jsonDecode(utf8.decode(response.bodyBytes));
      if (data is! Map<String, dynamic>) throw _invalid;
      return data;
    } on GitHubAuthException {
      rethrow;
    } on FormatException {
      throw _invalid;
    } on Exception {
      throw const GitHubAuthException(
        'Could not contact GitHub. Check your connection and try again.',
      );
    }
  }

  static Duration _duration(Object? seconds) {
    if (seconds is! int || seconds <= 0 || seconds > 86400) throw _invalid;
    return Duration(seconds: seconds);
  }

  static bool _validToken(Object? value, String prefix) =>
      value is String &&
      value.startsWith(prefix) &&
      RegExp(r'^[A-Za-z0-9_-]{5,1024}$').hasMatch(value);

  GitHubCredentials _credentials(Map<String, dynamic> data) {
    _checkError(data);
    final access = data['access_token'], refresh = data['refresh_token'];
    final expiry = data['expires_in'];
    if (data['token_type'] != 'bearer' ||
        !_validToken(access, 'ghu_') ||
        (refresh != null && !_validToken(refresh, 'ghr_')) ||
        (expiry != null && refresh == null) ||
        !const {null, '', 'offline_access'}.contains(data['scope'])) {
      throw _invalid;
    }
    return GitHubCredentials(
      token: access as String,
      refreshToken: refresh as String?,
      expiresAt: expiry == null ? null : _now().add(_duration(expiry)),
    );
  }

  // GitHub error codes, descriptions and transport exceptions can include
  // request data. Only fixed local strings may reach the dialog.
  static void _checkError(Map<String, dynamic> data) {
    switch (data['error']) {
      case null:
        return;
      case 'access_denied':
        throw const GitHubAuthException('GitHub sign-in was cancelled.');
      case 'expired_token' || 'token_expired' || 'bad_verification_code':
        throw _expired;
      case 'bad_refresh_token':
        throw _reconnect;
      case 'device_flow_disabled':
        throw const GitHubAuthException(
          'GitHub sign-in is not enabled for this app.',
        );
      case 'incorrect_client_credentials':
        throw const GitHubAuthException(
          'GitHub sign-in is not configured correctly.',
        );
      default:
        throw const GitHubAuthException('GitHub sign-in failed. Try again.');
    }
  }
}
