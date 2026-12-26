import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:core_app/data/github_device_flow.dart';
import 'package:core_app/ui/github_device_dialog.dart';
import 'package:core_app/ui/theme.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr/qr.dart';

const _url = 'https://github.com/login/device';
const _qr = ValueKey('github-device-qr');
const _device = 'device_secret';
const _token = 'ghu_fixture';
const _refresh = 'ghr_fixture';

class _SignIn {
  final result = Completer<GitHubDeviceSession?>();
  final polls = <Completer<void>>[];
  var requests = 0;
  var exchanges = 0;
  var expires = 900;
  var verificationUrl = _url;
  String? denied;

  Future<http.Response> request(http.Request request) async {
    final json = switch (request.url.path) {
      '/login/device/code' => {
        'device_code': _device,
        'user_code': ++requests == 1 ? 'ABCD-1234' : 'TEST-9876',
        'verification_uri': verificationUrl,
        'expires_in': expires,
      },
      '/login/oauth/access_token' =>
        denied == null
            ? {
                'access_token': _token,
                'token_type': 'bearer',
                'refresh_token': _refresh,
              }
            : {'error': denied, 'error_description': _device},
      '/user' => {'login': 'example', 'id': 17},
      _ => throw StateError('Unexpected test request'),
    };
    if (request.url.path == '/login/oauth/access_token') exchanges++;
    return http.Response(jsonEncode(json), 200);
  }

  Future<void> open(
    WidgetTester tester, {
    Size size = const Size(1280, 800),
    double scale = 1,
  }) async {
    final flow = GitHubDeviceFlow(
      clientId: 'fixture',
      client: MockClient(request),
      wait: (_) {
        final next = Completer<void>();
        polls.add(next);
        return next.future;
      },
    );
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: coreTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => FilledButton(
              onPressed: () async =>
                  result.complete(await showGitHubDeviceDialog(context, flow)),
              child: const Text('GitHub access'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('GitHub access'));
    await tester.pumpAndSettle();
  }
}

void _noSecrets() {
  for (final secret in [_device, _token, _refresh]) {
    expect(find.textContaining(secret), findsNothing);
    expect(find.bySemanticsLabel(RegExp(secret)), findsNothing);
  }
}

Future<void> _checkQr(WidgetTester tester) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(_qr));
  final pixels = await tester.runAsync(() async {
    final image = await boundary.toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    image.dispose();
    return bytes!;
  });
  final width = boundary.size.width.toInt();
  // Compare every module in the rendered QR and the four-module quiet zone
  // against the public URI, independently of any service-provided code.
  final expected = QrImage(
    QrCode.fromData(data: _url, errorCorrectLevel: QrErrorCorrectLevel.Q),
  );
  final n = expected.moduleCount;
  final cell = width ~/ (n + 8);
  expect(cell, greaterThanOrEqualTo(5));
  final mid = (width - n * cell) ~/ 2 + cell ~/ 2;
  for (int y = -4; y < n + 4; y++) {
    for (int x = -4; x < n + 4; x++) {
      final dark = x >= 0 && y >= 0 && x < n && y < n && expected.isDark(y, x);
      final pos = (mid + y * cell) * width + mid + x * cell;
      expect(pixels!.getUint32(pos * 4), dark ? 0x000000ff : 0xffffffff);
    }
  }
}

void main() {
  testWidgets(
    'Deck QR is only the public URL and controller approval is explicit',
    (tester) async {
      final flow = _SignIn();
      await flow.open(tester);
      expect(find.text('ABCD-1234'), findsOneWidget);
      expect(find.text(_url), findsOneWidget);
      expect(find.textContaining('Expires in'), findsOneWidget);
      _noSecrets();
      await _checkQr(tester);
      flow.polls.single.complete();
      await tester.pumpAndSettle();
      expect(flow.result.isCompleted, isFalse);
      expect(find.text('@example'), findsOneWidget);
      expect(find.text('ABCD-1234'), findsNothing);
      expect(find.byKey(_qr), findsNothing);
      _noSecrets();
      // Same focus traversal and activation used by GameLibrary.pad().
      final cancel = FocusManager.instance.primaryFocus!;
      expect(cancel.focusInDirection(TraversalDirection.right), isTrue);
      await tester.pumpAndSettle();
      Actions.maybeInvoke(
        FocusManager.instance.primaryFocus!.context!,
        const ActivateIntent(),
      );
      await tester.pumpAndSettle();
      final session = await flow.result.future;
      expect(session!.login, 'example');
      expect(session.userId, 17);
      expect(session.token, _token);
    },
  );

  testWidgets('controller back cancels immediately, even mid-poll', (
    tester,
  ) async {
    final flow = _SignIn();
    await flow.open(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    flow.polls.single.complete();
    await tester.pumpAndSettle();
    expect(await flow.result.future, isNull);
    expect(flow.exchanges, 0);
    expect(find.text('@example'), findsNothing);
  });

  testWidgets(
    'expiration hides the code, retry ignores late approval of the old code',
    (tester) async {
      final flow = _SignIn()..expires = 3;
      await flow.open(tester);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(find.textContaining('expired'), findsOneWidget);
      expect(find.byKey(_qr), findsNothing);
      expect(find.text('ABCD-1234'), findsNothing);
      flow.expires = 900;
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('TEST-9876'), findsOneWidget);
      flow.polls.first.complete();
      await tester.pumpAndSettle();
      expect(flow.exchanges, 0);
      flow.polls.last.complete();
      await tester.pumpAndSettle();
      expect(find.text('@example'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(await flow.result.future, isNull);
    },
  );

  testWidgets('Deck keeps both QR and code visible at 200% text', (
    tester,
  ) async {
    final flow = _SignIn();
    await flow.open(tester, scale: 2);
    expect(tester.takeException(), isNull);
    final bounds = tester.getRect(find.byType(Dialog));
    for (final target in [
      find.byKey(_qr),
      find.text('ABCD-1234'),
      find.text('Cancel'),
    ]) {
      final rect = tester.getRect(target);
      expect(bounds.contains(rect.topLeft), isTrue);
      expect(bounds.contains(rect.bottomRight), isTrue);
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(await flow.result.future, isNull);
  });

  testWidgets(
    'denial hides codes and server error details on a narrow display',
    (tester) async {
      final flow = _SignIn()..denied = 'access_denied';
      await flow.open(tester, size: const Size(390, 844), scale: 1.6);
      expect(tester.takeException(), isNull);
      expect(find.text('Cancel').hitTestable(), findsOneWidget);
      flow.polls.single.complete();
      await tester.pumpAndSettle();
      expect(find.textContaining('cancelled'), findsOneWidget);
      expect(find.byKey(_qr), findsNothing);
      _noSecrets();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(await flow.result.future, isNull);
    },
  );

  testWidgets('a verification URL with a query cannot reach the QR', (
    tester,
  ) async {
    final flow = _SignIn()..verificationUrl = '$_url?device_code=$_device';
    await flow.open(tester);
    expect(flow.polls, isEmpty);
    expect(find.byKey(_qr), findsNothing);
    expect(find.text('ABCD-1234'), findsNothing);
    _noSecrets();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(await flow.result.future, isNull);
  });
}
