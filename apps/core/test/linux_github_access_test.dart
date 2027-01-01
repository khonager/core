import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:core_app/data/core_updater.dart';
import 'package:core_app/data/github.dart';
import 'package:core_app/data/github_device_flow.dart';
import 'package:core_app/data/library.dart';
import 'package:core_app/domain/project.dart';
import 'package:core_app/platform/device.dart';
import 'package:core_app/platform/linux_self_update.dart';
import 'package:core_app/platform/linux_store.dart';
import 'package:core_app/ui/linux_home.dart';
import 'package:core_app/ui/theme.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _EmptyStore extends LinuxStore {
  _EmptyStore() : super(dataHome: Directory.systemTemp.path);
  @override
  Future<Map<String, dynamic>?> localEntry(String id) async => null;
  @override
  Future<bool> running(String id) async => false;
}

class _Deck {
  final approval = Completer<void>();
  final requests = <http.Request>[];
  final storage = const FlutterSecureStorage();
  late Library library;

  Project game(String id) => Project(
    id: id,
    name: '$id game',
    description: 'Linux fixture',
    repository: 'example/$id',
    linuxX64: {
      'schema': 1,
      'asset': 'Game-{version}-Linux-x86_64.tar.gz',
      'executable': 'Game/game',
      'files': ['Game/game.pck'],
      'private': id == 'Private',
    },
  );

  Future<http.Response> respond(http.Request request) async {
    requests.add(request);
    final Object response = switch (request.url.path) {
      '/login/device/code' => {
        'user_code': 'DECK-1234',
        'device_code': 'fixture-private',
        'verification_uri': 'https://github.com/login/device',
        'expires_in': 900,
      },
      '/login/oauth/access_token' => {
        'token_type': 'bearer',
        'access_token': 'ghu_fixture',
        'refresh_token': 'ghr_fixture',
        'expires_in': 28800,
      },
      '/user' => {'id': 17, 'login': 'deck-user'},
      '/repos/example/Public/releases' || '/repos/example/Private/releases' => [
        {
          'tag_name': 'v1.2.3',
          'prerelease': false,
          'assets': [
            {
              'name': 'Game-1.2.3-Linux-x86_64.tar.gz',
              'size': 1000000,
              'id': 123,
              'digest': 'sha256:${'a' * 64}',
            },
          ],
        },
      ],
      _ => throw StateError('Unexpected test request'),
    };
    return http.Response(jsonEncode(response), 200);
  }

  Future<void> open(WidgetTester tester, {required String clientId}) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    final client = MockClient(respond);
    library = Library(
      preferences: await SharedPreferences.getInstance(),
      github: GitHub(client: client),
      auth: GitHubDeviceFlow(
        client: client,
        clientId: clientId,
        wait: (_) => approval.future,
      ),
      device: Device(),
    )..projects = [game('Public'), game('Private')];
    expect(library.device.linux, isTrue);
    addTearDown(library.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: coreTheme(),
        home: GameLibrary(
          projects: library.projects,
          library: library,
          store: _EmptyStore(),
          updater: CoreUpdater(
            cache: Directory.systemTemp,
            installer: LinuxSelfUpdate(home: ''),
            publicGitHub: GitHub(client: client),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }
}

// Steam Input's shoulder button traverses focus, A activates the focused item.
Future<void> _press(WidgetTester tester, String label) async {
  final buttons = find.ancestor(
    of: find.text(label),
    matching: find.byWidgetPredicate((widget) => widget is ButtonStyleButton),
  );
  expect(buttons, findsOneWidget, reason: 'No unique $label control');
  for (var i = 0; i < 18; i++) {
    final focused = FocusManager.instance.primaryFocus?.context;
    if (focused != null &&
        find
            .ancestor(of: find.byWidget(focused.widget), matching: buttons)
            .evaluate()
            .isNotEmpty) {
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      return;
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
  }
  fail('No controller focus on $label');
}

void main() {
  final linux = TargetPlatformVariant.only(TargetPlatform.linux);
  testWidgets(
    'Public Deck screen offers QR and retries only limited Core metadata',
    (tester) async {
      final deck = _Deck();
      await deck.open(tester, clientId: 'Iv1.fixture');
      try {
        await tester.tap(find.text('GitHub access'));
        await tester.pumpAndSettle();
        expect(find.text('Use a token'), findsNothing);
        await tester.tap(find.text('Sign in with phone'));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('github-device-qr')), findsOneWidget);
        expect(find.text('DECK-1234'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        deck.approval.complete();
        await tester.pumpAndSettle();
        expect(await deck.storage.readAll(), isEmpty);
        expect(
          deck.requests.where((r) => r.url.path == '/login/oauth/access_token'),
          isEmpty,
        );
        final lib = deck.library;
        expect(await lib.coreQuota(), isNull);
        await lib.connectCredentials(
          const GitHubDeviceSession(
            login: 'deck-user',
            userId: 17,
            token: 'ghu_fixture',
          ),
        );
        final calls = <bool>[];
        final value = await checkCoreMetadata(lib.publicGitHub, lib.coreQuota, (
          client,
        ) async {
          calls.add(client.connected);
          if (!client.connected) {
            throw GitHubException('limited', statusCode: 429);
          }
          return 42;
        });
        expect(value, 42);
        expect(calls, [false, true]);
        expect(lib.publicGitHub.connected, false);
        await expectLater(
          checkCoreMetadata(lib.publicGitHub, lib.coreQuota, (client) async {
            expect(client.connected, false);
            throw GitHubException('missing', statusCode: 404);
          }),
          throwsA(isA<GitHubException>()),
        );
        await lib.connect(null);
        expect(await lib.coreQuota(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
      }
    },
    variant: linux,
  );

  testWidgets(
    'Deck connects a private game by phone, confirms the account and disconnects',
    (tester) async {
      final deck = _Deck();
      await deck.open(tester, clientId: 'Iv1.fixture');
      try {
        expect(find.text('Install'), findsOneWidget);
        expect(find.text('GitHub access'), findsOneWidget);
        expect(find.text('Private game'), findsNothing);
        await tester.tap(find.text('Supported on this device'));
        await tester.pumpAndSettle();
        await _press(tester, 'Private game');
        await _press(tester, 'GitHub access');
        expect(find.byType(TextField), findsNothing);
        await _press(tester, 'Sign in with phone');
        expect(find.text('DECK-1234'), findsOneWidget);
        expect(find.byKey(const ValueKey('github-device-qr')), findsOneWidget);
        expect(find.byType(TextField), findsNothing);
        deck.approval.complete();
        await tester.pumpAndSettle();
        expect(find.text('@deck-user'), findsOneWidget);
        expect(await deck.storage.readAll(), isEmpty);
        expect(deck.library.github.connected, isFalse);
        expect(deck.requests.map((r) => r.url.path), [
          '/repos/example/Public/releases',
          '/login/device/code',
          '/login/oauth/access_token',
          '/user',
        ]);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(find.text('Install'), findsOneWidget);
        expect(find.text('GitHub connected'), findsOneWidget);
        expect(deck.requests.last.url.path, '/repos/example/Private/releases');
        expect(
          deck.requests.last.headers['Authorization'],
          'Bearer ghu_fixture',
        );
        final saved = await deck.storage.readAll();
        expect(saved.keys, ['github.auth']);
        expect(jsonDecode(saved['github.auth']!)['token'], 'ghu_fixture');
        await tester.ensureVisible(find.byTooltip('Refresh'));
        await tester.tap(find.byTooltip('Refresh'));
        await tester.pumpAndSettle();
        final public = deck.requests.where(
          (r) => r.url.path == '/repos/example/Public/releases',
        );
        expect(public.length, 2);
        expect(public.every((r) => r.headers['Authorization'] == null), isTrue);
        final before = deck.requests.length;
        await _press(tester, 'GitHub connected');
        await _press(tester, 'Disconnect');
        expect(deck.library.github.connected, isFalse);
        expect(await deck.storage.readAll(), isEmpty);
        expect(deck.requests.length, before);
        expect(find.text('Connect GitHub'), findsOneWidget);
        expect(find.text('Install'), findsNothing);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
      }
    },
    variant: linux,
  );

  testWidgets(
    'without a client ID public games work and token entry requires explicit selection',
    (tester) async {
      final deck = _Deck();
      await deck.open(tester, clientId: '');
      try {
        expect(find.text('Install'), findsOneWidget);
        expect(find.text('GitHub access'), findsNothing);
        expect(find.text('Connect GitHub'), findsNothing);
        expect(find.byType(TextField), findsNothing);
        expect(find.text('Private game'), findsNothing);
        await tester.tap(find.text('Supported on this device'));
        await tester.pumpAndSettle();
        await _press(tester, 'Private game');
        await _press(tester, 'Connect GitHub');
        expect(
          find.textContaining('Phone sign-in is not configured'),
          findsOneWidget,
        );
        expect(find.text('Sign in with phone'), findsNothing);
        expect(find.byType(TextField), findsNothing);
        await _press(tester, 'Use a token');
        expect(
          tester.widget<TextField>(find.byType(TextField)).obscureText,
          isTrue,
        );
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        await tester.pump(const Duration(milliseconds: 300));
        expect(deck.requests.map((r) => r.url.path), [
          '/repos/example/Public/releases',
        ]);
        expect(await deck.storage.readAll(), isEmpty);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
      }
    },
    variant: linux,
  );
}
