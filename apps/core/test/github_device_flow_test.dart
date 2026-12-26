import 'dart:convert';

import 'package:core_app/data/github_device_flow.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _code = {
  'device_code': 'hidden-device-value',
  'user_code': 'ABCD-1234',
  'verification_uri': 'https://github.com/login/device',
  'expires_in': 900,
};
const _tokens = {
  'access_token': 'ghu_example',
  'refresh_token': 'ghr_example',
  'token_type': 'bearer',
  'expires_in': 28800,
  'scope': '',
};
const _account = {'login': 'example-user', 'id': 741};
const _old = GitHubCredentials(token: 'ghu_old', refreshToken: 'ghr_old');
const _client = 'Iv1.test-client';

class _Fixture {
  _Fixture(this.responses, {String clientId = _client}) {
    flow = GitHubDeviceFlow(
      clientId: clientId,
      now: () => now,
      wait: (duration) async {
        waits.add(duration.inSeconds);
        now = now.add(duration);
        afterWait?.call();
      },
      client: MockClient((request) async {
        final index = requests.length;
        requests.add(request);
        onRequest?.call(index);
        final response = responses[index];
        if (response is Exception) throw response;
        if (response is http.Response) return response;
        return http.Response(jsonEncode(response), 200);
      }),
    );
  }
  final List<Object> responses;
  final requests = <http.Request>[];
  final waits = <int>[];
  DateTime now = DateTime.utc(2026, 1);
  late final GitHubDeviceFlow flow;
  bool cancelled = false;
  void Function()? afterWait;
  void Function(int)? onRequest;

  Future<GitHubDeviceSession?> login() async =>
      flow.poll(await flow.start(), cancelled: () => cancelled);
}

Matcher _error([String? text]) => throwsA(
  isA<GitHubAuthException>()
      .having((e) => e.message, 'safe', isNot(contains('hidden')))
      .having(
        (e) => e.message,
        'message',
        text == null ? isNotEmpty : contains(text),
      ),
);

void main() {
  test(
    'public client waits, slows down and verifies only the approved identity',
    () async {
      final f = _Fixture([
        _code,
        {'error': 'authorization_pending'},
        {'error': 'slow_down', 'interval': 2},
        {'error': 'slow_down', 'interval': 19},
        _tokens,
        _account,
      ]);
      final code = await f.flow.start();
      expect(code.verificationUrl, GitHubDeviceFlow.verificationUrl);
      expect(code.userCode, 'ABCD-1234');
      expect(code.expiresAt, f.now.add(const Duration(minutes: 15)));
      final session = (await f.flow.poll(code, cancelled: () => false))!;
      expect(f.waits, [5, 5, 10, 19]);
      expect(session.login, 'example-user');
      expect(session.userId, 741);
      expect(session.token, 'ghu_example');
      expect(session.refreshToken, 'ghr_example');
      expect(session.expiresAt, f.now.add(const Duration(hours: 8)));
      expect(
        session.toJson().keys,
        unorderedEquals(['token', 'refreshToken', 'expiresAt']),
      );
      expect(f.requests.length, 6);
      for (final request in f.requests) {
        expect(request.followRedirects, isFalse);
        expect(request.headers['Accept'], 'application/json');
        expect(request.url.hasQuery, isFalse);
      }
      final start = f.requests.first;
      expect(start.url.toString(), 'https://github.com/login/device/code');
      expect(start.method, 'POST');
      expect(start.bodyFields, {'client_id': _client});
      expect(start.headers['Authorization'], isNull);
      for (final poll in f.requests.skip(1).take(4)) {
        expect(poll.method, 'POST');
        expect(
          poll.url.toString(),
          'https://github.com/login/oauth/access_token',
        );
        expect(poll.headers['Authorization'], isNull);
        expect(poll.bodyFields, {
          'client_id': _client,
          'device_code': _code['device_code'],
          'grant_type': 'urn:ietf:params:oauth:grant-type:device_code',
        });
      }
      final account = f.requests.last;
      expect(account.url.toString(), 'https://api.github.com/user');
      expect(account.method, 'GET');
      expect(account.headers['Authorization'], 'Bearer ghu_example');
    },
  );

  test('device tokens rotate without a secret or scope', () async {
    final f = _Fixture([_tokens]);
    final session = await f.flow.refresh(_old);
    expect(session.token, 'ghu_example');
    expect(session.refreshToken, 'ghr_example');
    expect(session.expiresAt, f.now.add(const Duration(hours: 8)));
    final r = f.requests.single;
    expect(r.method, 'POST');
    expect(r.followRedirects, isFalse);
    expect(r.url.toString(), 'https://github.com/login/oauth/access_token');
    expect(r.bodyFields, {
      'client_id': _client,
      'refresh_token': 'ghr_old',
      'grant_type': 'refresh_token',
    });
  });

  test('nonexpiring GitHub App credentials work and never refresh', () async {
    final f = _Fixture([
      _code,
      {'access_token': 'ghu_test', 'token_type': 'bearer'},
      _account,
    ]);
    final session = (await f.login())!;
    expect(session.expiresAt, isNull);
    await expectLater(f.flow.refresh(session), _error('expired'));
    expect(f.requests.length, 3);
  });

  test('only the exact GitHub verification address is accepted', () async {
    for (final uri in [
      'http://github.com/login/device',
      'https://github.com@evil.invalid/login/device',
      'https://github.com.evil.invalid/login/device',
      'https://github.com/login/device?code=hidden',
      'https://github.com:9000/login/device',
      'https://github.com/redirect',
      'https://github.com/login/device#hidden',
      'https://example.com/login/device',
    ]) {
      await expectLater(
        _Fixture([
          {..._code, 'verification_uri': uri},
        ]).flow.start(),
        _error(),
      );
    }
    final missing = _Fixture([], clientId: '');
    expect(missing.flow.configured, isFalse);
    await expectLater(missing.flow.start(), _error('configured'));
    expect(missing.requests, isEmpty);
  });

  test('invalid code or lifetime fields cannot enter polling', () async {
    for (final malformed in [
      {'user_code': 'hidden\\nhttp://other'},
      {'device_code': 42},
      {'interval': 0},
      {'expires_in': -1},
      {'expires_in': '900'},
      {'expires_in': 1 << 60},
    ]) {
      await expectLater(
        _Fixture([
          {..._code, ...malformed},
        ]).flow.start(),
        _error(),
      );
    }
  });

  test(
    'never polls at or beyond local expiry or accepts a late result',
    () async {
      final f = _Fixture([
        {..._code, 'expires_in': 3},
      ]);
      await expectLater(f.login(), _error('expired'));
      expect(f.requests.length, 1);
      expect(f.waits, [3]);
      final late = _Fixture([_code, _tokens]);
      late.onRequest = (i) {
        if (i == 1) late.now = late.now.add(const Duration(hours: 1));
      };
      await expectLater(late.login(), _error('expired'));
      expect(late.requests.length, 2);
    },
  );

  test(
    'cancel before and during waits or either response discards credentials',
    () async {
      final before = _Fixture([_code])..cancelled = true;
      expect(await before.login(), isNull);
      expect(before.waits, isEmpty);
      final waiting = _Fixture([_code]);
      waiting.afterWait = () => waiting.cancelled = true;
      expect(await waiting.login(), isNull);
      expect(waiting.requests.length, 1);
      for (final stage in [1, 2]) {
        final f = _Fixture([_code, _tokens, _account]);
        f.onRequest = (i) {
          if (i == stage) f.cancelled = true;
        };
        expect(await f.login(), isNull);
        expect(f.requests.length, stage + 1);
      }
    },
  );

  test(
    'denials, expiry and untrusted server text never expose request data',
    () async {
      for (final error in {
        'access_denied': 'cancelled',
        'expired_token': 'expired',
        'hidden-device-value': 'failed',
        'device_flow_disabled': 'not enabled',
        'incorrect_client_credentials': 'configured',
      }.entries) {
        final f = _Fixture([
          _code,
          {'error': error.key, 'error_description': 'hidden'},
        ]);
        await expectLater(f.login(), _error(error.value));
      }
      for (final bad in [
        http.ClientException('hidden'),
        http.Response('hidden', 200),
        http.Response('hidden', 503),
        ['hidden'],
      ]) {
        await expectLater(_Fixture([bad]).flow.start(), _error());
      }
      await expectLater(
        _Fixture([
          {'error': 'bad_refresh_token'},
        ]).flow.refresh(_old),
        _error('expired'),
      );
    },
  );

  test(
    'redirects are rejected at every endpoint including profile and refresh',
    () async {
      final redirect = http.Response(
        'hidden',
        307,
        headers: {'location': 'https://evil.invalid'},
      );
      for (final sequence in [
        [redirect],
        [_code, redirect],
        [_code, _tokens, redirect],
      ]) {
        final f = _Fixture(sequence);
        await expectLater(f.login(), _error());
        expect(f.requests.length, sequence.length);
        expect(f.requests.last.followRedirects, isFalse);
      }
      final f = _Fixture([redirect]);
      await expectLater(f.flow.refresh(_old), _error());
      expect(f.requests.single.followRedirects, isFalse);
    },
  );

  test(
    'rate limits stop requests through retry-after or GitHub reset',
    () async {
      for (final status in [429, 403]) {
        final origin = DateTime.utc(2026, 1).millisecondsSinceEpoch ~/ 1000;
        final limited = http.Response(
          'hidden',
          status,
          headers: status == 429
              ? {'retry-after': '23'}
              : {
                  'x-ratelimit-remaining': '0',
                  'x-ratelimit-reset': '${origin + 23}',
                },
        );
        final f = _Fixture([limited, _code]);
        await expectLater(f.flow.start(), _error('rate limited'));
        f.now = f.now.add(const Duration(seconds: 22));
        await expectLater(f.flow.start(), _error('rate limited'));
        expect(f.requests.length, 1);
        f.now = f.now.add(const Duration(seconds: 1));
        await f.flow.start();
        expect(f.requests.length, 2);
      }
    },
  );

  test(
    'refuses OAuth tokens, overbroad scopes and unverified accounts',
    () async {
      for (final bad in [
        {'access_token': 'gho_hidden'},
        {'access_token': 'ghu_hidden\ninvalid'},
        {'scope': 'repo'},
        {'token_type': 'Basic'},
        {'expires_in': 0},
        {'refresh_token': 'bad'},
      ]) {
        final f = _Fixture([
          _code,
          {..._tokens, ...bad},
        ]);
        await expectLater(f.login(), _error());
        expect(f.requests.length, 2);
      }
      for (final bad in [
        {'login': ''},
        {'login': 'hidden\nname'},
        {'id': 0},
        {'id': '12'},
      ]) {
        await expectLater(
          _Fixture([
            _code,
            _tokens,
            {..._account, ...bad},
          ]).login(),
          _error(),
        );
      }
    },
  );
}
