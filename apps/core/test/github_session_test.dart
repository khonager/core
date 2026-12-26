import 'dart:async';
import 'dart:convert';

import 'package:core_app/data/github.dart';
import 'package:core_app/data/github_device_flow.dart';
import 'package:core_app/data/library.dart';
import 'package:core_app/platform/device.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _LinuxDevice extends Device {
  bool storageAvailable = true;

  @override
  bool get secureStorage => storageAvailable && super.secureStorage;
  @override
  bool get linux => true;
  @override
  bool get android => false;
}

class _Session {
  final storage = const FlutterSecureStorage();
  final device = _LinuxDevice();
  final requests = <http.Request>[];
  final refreshStarted = Completer<void>();
  final releaseRefresh = Completer<void>();
  int refreshes = 0;
  int lifetime = 28800;
  bool failRefresh = false;
  Library? _library;

  Future<http.Response> _respond(http.Request request) async {
    requests.add(request);
    http.Response ok(Object value) => http.Response(jsonEncode(value), 200);
    switch (request.url.path) {
      case '/login/device/code':
        return ok({
          'device_code': 'device-private',
          'user_code': 'ABCD-1234',
          'verification_uri': GitHubDeviceFlow.verificationUrl,
          'expires_in': 900,
        });
      case '/login/oauth/access_token':
        final rotating = request.bodyFields['grant_type'] == 'refresh_token';
        if (rotating) {
          refreshes++;
          if (!refreshStarted.isCompleted) refreshStarted.complete();
          await releaseRefresh.future.timeout(const Duration(seconds: 4));
          if (failRefresh) return http.Response('', 503);
        }
        return ok({
          'token_type': 'bearer',
          'access_token': rotating ? 'ghu_rotated' : 'ghu_initial',
          'refresh_token': rotating ? 'ghr_rotated' : 'ghr_initial',
          'expires_in': rotating ? 28800 : lifetime,
        });
      case '/user':
        return ok({'login': 'test-user', 'id': 42});
      case '/repos/khonager/core/commits':
        return ok([
          {
            'sha': 'a' * 40,
            'commit': {'message': 'account-only commit'},
          },
        ]);
      default:
        throw StateError('Unexpected network request');
    }
  }

  Future<Library> open() async {
    _library?.dispose();
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final client = MockClient(_respond);
    final library = Library(
      preferences: prefs,
      github: GitHub(client: client),
      auth: GitHubDeviceFlow(
        client: client,
        clientId: 'Iv1.test-client',
        wait: (_) async {},
      ),
      device: device,
    );
    _library = library;
    await library.init();
    expect(library.error, isNull);
    expect(library.deviceError, isNull);
    return library;
  }

  Future<Library> signIn() async {
    final library = await open();
    final auth = library.auth as GitHubDeviceFlow;
    final session = await auth.poll(await auth.start(), cancelled: () => false);
    expect(session!.login, 'test-user');
    await library.connectCredentials(session);
    return library;
  }

  Future<void> expectSecureSession(String version) async {
    final saved = await storage.readAll();
    expect(saved.keys, ['github.auth']);
    final credentials = GitHubCredentials.fromJson(
      jsonDecode(saved['github.auth']!),
    );
    expect(credentials.token, 'ghu_$version');
    expect(credentials.refreshToken, 'ghr_$version');
    expect(credentials.expiresAt, isNotNull);
    expect(_library!.github.headers['Authorization'], 'Bearer ghu_$version');
    expectNoPreferenceSecrets();
  }

  void expectNoPreferenceSecrets() {
    final prefs = _library!.preferences;
    for (final key in prefs.getKeys()) {
      expect(key, isNot(isIn(['github.auth', 'github.token'])));
      expect(
        '$key ${prefs.get(key)}',
        isNot(matches(r'gh[ur]_|device-private|ABCD-1234|legacy-test-token')),
      );
    }
  }

  void dispose() {
    if (!releaseRefresh.isCompleted) releaseRefresh.complete();
    _library?.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Session fixture;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({
      'github.token': 'legacy-test-token',
    });
    fixture = _Session();
    addTearDown(fixture.dispose);
  });

  test(
    'a late private response cannot repopulate commits after sign-out',
    () async {
      final started = Completer<void>();
      final response = Completer<http.Response>();
      final client = MockClient((request) async {
        expect(request.headers['Authorization'], 'Bearer legacy-test-token');
        started.complete();
        return response.future;
      });
      final lib = Library(
        preferences: await SharedPreferences.getInstance(),
        github: GitHub(client: client),
        device: fixture.device,
      );
      addTearDown(lib.dispose);
      await lib.init();
      final pending = lib.refreshCommits(lib.projects.first, automatic: false);
      await started.future;
      await lib.connect(null);
      response.complete(
        http.Response(
          jsonEncode([
            {
              'sha': 'c' * 40,
              'commit': {'message': 'old account'},
            },
          ]),
          200,
        ),
      );
      await pending;
      expect(lib.commits, isEmpty);
      expect(lib.preferences.containsKey('commits.cache.v2'), isFalse);
    },
  );

  test(
    'verified device sign-in uses secure storage and one identity request across restart',
    () async {
      await fixture.signIn();
      await fixture.expectSecureSession('initial');
      final restored = await fixture.open();
      await restored.ensureAuth();
      await fixture.expectSecureSession('initial');
      expect(fixture.requests.map((r) => r.url.path), [
        '/login/device/code',
        '/login/oauth/access_token',
        '/user',
      ]);
      expect(fixture.requests.last.followRedirects, isFalse);
      expect(
        fixture.requests.last.headers['Authorization'],
        'Bearer ghu_initial',
      );
    },
  );

  test(
    'sign-out clears both credentials, visible commits and persistent account cache',
    () async {
      final library = await fixture.signIn();
      final core = library.projects.firstWhere((p) => p.id == 'core');
      await library.refreshCommits(core, automatic: false);
      expect(library.commits.single.title, 'account-only commit');
      expect(
        library.preferences.getString('commits.cache.v2'),
        contains('account-only commit'),
      );
      await library.connect(null);
      expect(library.github.connected, isFalse);
      expect(library.commits, isEmpty);
      expect(library.preferences.containsKey('commits.cache.v2'), isFalse);
      expect(
        library.preferences.containsKey(
          'commits.refresh.v2.${library.commitKey(core, false)}',
        ),
        isFalse,
      );
      expect(await fixture.storage.readAll(), isEmpty);
      final restored = await fixture.open();
      expect(restored.github.connected, isFalse);
      expect(restored.commits, isEmpty);
      fixture.expectNoPreferenceSecrets();
    },
  );

  test(
    'an expired session on disk rotates once and survives another restart',
    () async {
      await fixture.signIn();
      final expired = GitHubCredentials(
        token: 'ghu_initial',
        refreshToken: 'ghr_initial',
        expiresAt: DateTime.utc(2001),
      );
      await fixture.storage.write(
        key: 'github.auth',
        value: jsonEncode(expired.toJson()),
      );
      fixture.releaseRefresh.complete();
      final restored = await fixture.open();
      await restored.ensureAuth();
      await fixture.expectSecureSession('rotated');
      expect(fixture.requests.last.bodyFields['refresh_token'], 'ghr_initial');
      final next = await fixture.open();
      await next.ensureAuth();
      await fixture.expectSecureSession('rotated');
      expect(fixture.refreshes, 1);
    },
  );

  test(
    'concurrent callers share one refresh and retry together after a temporary failure',
    () async {
      fixture.lifetime = 60;
      fixture.failRefresh = true;
      final library = await fixture.signIn();
      final pending = List.generate(6, (_) => library.ensureAuth());
      final failed = Future.wait(
        pending.map((f) => expectLater(f, throwsA(isA<GitHubAuthException>()))),
      );
      await fixture.refreshStarted.future.timeout(const Duration(seconds: 3));
      fixture.releaseRefresh.complete();
      await failed;
      expect(fixture.refreshes, 1);
      await fixture.expectSecureSession('initial');
      fixture.failRefresh = false;
      await Future.wait(List.generate(6, (_) => library.ensureAuth()));
      expect(fixture.refreshes, 2);
      await fixture.expectSecureSession('rotated');
      await library.ensureAuth();
      expect(fixture.refreshes, 2);
    },
  );

  test(
    'missing secure storage cannot silently establish a device session',
    () async {
      fixture.device.storageAvailable = false;
      await expectLater(fixture.signIn(), throwsA(isA<GitHubAuthException>()));
      expect(fixture._library!.github.connected, isFalse);
      expect(await fixture.storage.readAll(), {
        'github.token': 'legacy-test-token',
      });
      fixture.expectNoPreferenceSecrets();
    },
  );

  for (final rejected in [false, true]) {
    test(
      'sign-out wins over a pending ${rejected ? "failed" : "successful"} refresh',
      () async {
        fixture.lifetime = 60;
        fixture.failRefresh = rejected;
        final library = await fixture.signIn();
        final refreshing = expectLater(
          library.ensureAuth(),
          rejected ? throwsA(isA<GitHubAuthException>()) : completes,
        );
        await fixture.refreshStarted.future.timeout(const Duration(seconds: 3));
        final signedOut = library.connect(null);
        // Sign-out may wait until GitHub returns, but must never let a late
        // rotation repopulate either in-memory or persistent credentials.
        fixture.releaseRefresh.complete();
        await Future.wait([refreshing, signedOut]);
        expect(library.github.connected, isFalse);
        expect(await fixture.storage.readAll(), isEmpty);
        final reopened = await fixture.open();
        await reopened.ensureAuth();
        expect(reopened.github.connected, isFalse);
        expect(fixture.refreshes, 1);
        fixture.expectNoPreferenceSecrets();
      },
    );
  }
}
