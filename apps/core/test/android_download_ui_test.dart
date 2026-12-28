import 'dart:convert';

import 'package:core_app/data/github.dart';
import 'package:core_app/data/library.dart';
import 'package:core_app/main.dart';
import 'package:core_app/platform/device.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _key = 'trace.dev';
const _job = 'existing-partial';
const _temporaryLink =
    'https://release-assets.githubusercontent.com/synthetic-link';
const _url = 'https://github.com/khonager/Trace/releases';
const _asset =
    'https://api.github.com/repos/khonager/Trace/releases/assets/958673702';
const _digest =
    'sha256:963bfb68dd8deb43006f496c358d80ddd6abe2f009a3df296fc9fcfe2ec25c1e';
const _release = {
  'tag_name': 'dev-latest',
  'prerelease': true,
  'draft': false,
  'published_at': '2026-12-28T13:32:51Z',
  'html_url': '$_url/tag/dev-latest',
  'body': 'Version: `0.1.0-dev.87`',
  'assets': [
    {
      'id': 958673702,
      'url': _asset,
      'digest': _digest,
      'name': 'Trace-unstable-android.apk',
      'size': 124571464,
      'browser_download_url':
          '$_url/download/dev-latest/Trace-unstable-android.apk',
    },
  ],
};

class _Phone extends Device {
  _Phone(this.recovery, {this.android = true});
  @override
  final bool android;
  @override
  bool get secureStorage => false;
  @override
  bool get linux => false;
  @override
  bool get windows => !android;
  @override
  bool get windowsX64 => false;
  @override
  Future<List<String>> supportedAbis() async => ['arm64-v8a'];
  @override
  Future<int?> androidApi() async => 35;

  String? recovery;
  String? api = _asset, digest = _digest;
  int assetRequests = 0;
  bool cancelled = false, oldFailure = false, offline = false;
  final actions = <MethodCall>[];

  @override
  Future<Map<String, dynamic>> status(String id, String? packageId) async => {
    'phase': id == _key && !cancelled
        ? 'downloading'
        : oldFailure && id == 'trace.stable'
        ? 'failed'
        : 'none',
    if (packageId == 'chat.trace.client') 'version': '0.1.0-dev.80',
    if (id == _key && !cancelled) ...{
      'progress': 0.35,
      'releaseTag': 'dev-latest',
      'transferId': _job,
      'assetApi': api,
      'targetDigest': digest,
      if (recovery != null) 'recovery': recovery,
      if (offline) 'offline': true,
      if (recovery == 'refresh') ...{'job': _job, 'api': _asset},
    },
  };

  Future<Object?> platformCall(MethodCall call) async {
    actions.add(call);
    if (call.method == 'cancel') cancelled = true;
    if (call.method == 'resumeDownload' || call.method == 'renewDownload') {
      recovery = null;
    }
    return null;
  }
}

Future<Library> _start(
  WidgetTester t,
  _Phone phone, {
  bool cached = true,
  bool development = true,
}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = const Size(412, 915);
  addTearDown(t.view.resetDevicePixelRatio);
  addTearDown(t.view.resetPhysicalSize);
  final messenger = t.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(Device.channel, phone.platformCall);
  addTearDown(() => messenger.setMockMethodCallHandler(Device.channel, null));
  SharedPreferences.setMockInitialValues({
    'release.development.trace': development,
    if (cached)
      'cache.v1.trace': jsonEncode({
        'releases': [_release],
      }),
    'refresh.attempt.v1.trace': DateTime.now().millisecondsSinceEpoch,
  });
  final lib = Library(
    device: phone,
    preferences: await SharedPreferences.getInstance(),
    github: GitHub(
      client: MockClient((request) async {
        if (!cached) throw http.ClientException('offline');
        if (request.url.toString() == _asset) {
          if (++phone.assetRequests == 1) return http.Response('', 503);
          return http.Response('', 302, headers: {'location': _temporaryLink});
        }
        final path = request.url.path;
        if (path.endsWith('/releases/latest')) return http.Response('{}', 404);
        return http.Response(
          jsonEncode(
            path.endsWith('/releases')
                ? [_release]
                : path.endsWith('/commits')
                ? []
                : {'workflow_runs': []},
          ),
          200,
        );
      }),
    ),
  );
  addTearDown(lib.dispose);
  await t.runAsync(lib.init);
  if (!phone.android) {
    lib.downloads[_key] = await phone.status(_key, null);
  }
  await t.pumpWidget(CoreApp(library: lib));
  await t.pumpAndSettle();
  if (!phone.android) await _tap(t, 'Supported on this device');
  await t.enterText(find.byType(TextField).first, 'Trac');
  await t.pumpAndSettle();
  expect(find.text('Trace'), findsOneWidget);
  return lib;
}

Future<void> _tap(WidgetTester t, String label) async {
  final control = find.text(label);
  await t.ensureVisible(control);
  await t.tap(control);
  await t.pumpAndSettle();
}

void _progress(WidgetTester t, String status) {
  expect(find.text('$status · 35%'), findsOneWidget);
  expect(
    t
        .widgetList<LinearProgressIndicator>(
          find.byType(LinearProgressIndicator),
        )
        .map((w) => w.value),
    contains(.35),
  );
}

void main() {
  for (final (reason, label, action) in [
    ('paused', 'Download paused', 'Resume download'),
    ('retrying', 'Waiting to retry', 'Retry now'),
  ]) {
    testWidgets(
      'Trace at 35% shows $reason in the queue and resumes the original job',
      (t) async {
        final phone = _Phone(reason);
        final lib = await _start(t, phone);
        _progress(t, label);
        await _tap(t, 'Trace');
        _progress(t, label);
        expect(find.textContaining('0.1.0-dev.87'), findsWidgets);
        expect(find.text('Cancel download'), findsOneWidget);
        expect(phone.actions, isEmpty);
        await _tap(t, action);
        expect(phone.actions.single.method, 'resumeDownload');
        expect(phone.actions.single.arguments, {'id': _key, 'job': _job});
        _progress(t, 'Downloading');
        expect(find.text('Resume download'), findsNothing);
        expect(find.text('Retry now'), findsNothing);
        expect(lib.downloads[_key]?['transferId'], _job);
        await lib.preferences.setBool('autoUpdate.pending.$_key', true);
        await _tap(t, 'Cancel download');
        expect(phone.actions.map((call) => call.method), [
          'resumeDownload',
          'cancel',
        ]);
        expect(phone.actions.last.arguments['id'], _key);
        expect(
          lib.preferences.getBool('autoUpdate.pending.$_key'),
          isNot(true),
        );
        expect(find.text('Cancel download'), findsNothing);
      },
    );
  }

  testWidgets(
    'Offline with no release cache keeps the checkpoint and cancellation available',
    (t) async {
      final phone = _Phone('offline')..offline = true;
      final lib = await _start(t, phone, cached: false);
      _progress(t, 'Offline · Waiting for internet');
      await _tap(t, 'Trace');
      _progress(t, 'Offline · Waiting for internet');
      expect(find.text('Retry now'), findsNothing);
      expect(find.text('Resume download'), findsNothing);
      expect(find.textContaining('No development release'), findsNothing);
      phone.recovery = 'paused';
      await lib.pollDevice();
      await t.pumpAndSettle();
      _progress(t, 'Download paused');
      expect(find.text('Resume download'), findsOneWidget);
      await _tap(t, 'Cancel download');
      expect(phone.actions.single.method, 'cancel');
      expect(find.text('Resume download'), findsNothing);
    },
  );

  testWidgets(
    'A refreshing link is recoverable without exposing its URL or the job',
    (t) async {
      final phone = _Phone('refresh');
      final lib = await _start(t, phone);
      await _tap(t, 'Trace');
      _progress(t, 'Download paused');
      expect(find.textContaining('Reconnect GitHub to resume'), findsOneWidget);
      expect(find.text('Cancel download'), findsOneWidget);
      expect(phone.actions, isEmpty);
      lib.github.token = 'fixture';
      // Let the first simulated HTTP failure settle before the manual retry.
      await t.runAsync(() async {
        await lib.pollDevice();
        await Future<void>.delayed(Duration.zero);
      });
      await t.pumpAndSettle();
      _progress(t, 'Waiting for a new download link');
      expect(phone.assetRequests, 1);
      final retry = find.text('Retry now');
      await t.ensureVisible(retry);
      await t.runAsync(() async {
        await t.tap(retry);
        await Future<void>.delayed(Duration.zero);
      });
      await lib.pollDevice();
      await t.pumpAndSettle();
      expect(phone.assetRequests, 2);
      expect(phone.actions.single.method, 'renewDownload');
      expect(phone.actions.single.arguments, {
        'id': _key,
        'job': _job,
        'url': _temporaryLink,
      });
      _progress(t, 'Downloading');
      for (final value in [_job, _asset, _temporaryLink]) {
        expect(find.textContaining(value), findsNothing);
      }
    },
  );

  testWidgets('A replaced rolling asset never relabels the pending download', (
    t,
  ) async {
    final phone = _Phone('paused');
    final lib = await _start(t, phone);
    await _tap(t, 'Trace');
    expect(find.text('0.1.0-dev.87'), findsOneWidget);
    for (final (api, digest) in [
      (
        'https://api.github.com/repos/khonager/Trace/releases/assets/1',
        _digest,
      ),
      (_asset, 'sha256:${'a' * 64}'),
      (null, null),
    ]) {
      phone
        ..api = api
        ..digest = digest;
      await lib.pollDevice();
      await t.pumpAndSettle();
      expect(find.textContaining('0.1.0-dev.87'), findsNothing);
      expect(
        find.textContaining('Version details unavailable'),
        findsOneWidget,
      );
      expect(find.text('Latest development release'), findsNothing);
      expect(find.text('Changelog'), findsNothing);
      expect(find.text('Resume download'), findsOneWidget);
      expect(find.text('Cancel download'), findsOneWidget);
      _progress(t, 'Download paused');
    }
    expect(phone.actions, isEmpty);
  });

  testWidgets(
    'A queued Development job does not override a saved Stable selection',
    (t) async {
      final phone = _Phone('paused')..oldFailure = true;
      final lib = await _start(t, phone, development: false);
      _progress(t, 'Download paused');
      await _tap(t, 'Trace');
      expect(
        find.textContaining('Select Development to manage'),
        findsOneWidget,
      );
      expect(find.text('Resume download'), findsNothing);
      expect(lib.preferences.getBool('release.development.trace'), isFalse);
      await _tap(t, 'Development');
      expect(find.text('Resume download'), findsOneWidget);
      expect(phone.actions, isEmpty);
    },
  );

  testWidgets(
    'A stale Android queue entry cannot expose APK recovery on desktop',
    (t) async {
      final desktop = _Phone('paused', android: false);
      await _start(t, desktop);
      expect(find.textContaining('Download paused'), findsNothing);
      await _tap(t, 'Trace');
      for (final text in [
        'Resume download',
        'Cancel download',
        'Retry now',
        'APK',
      ]) {
        expect(find.textContaining(text), findsNothing);
      }
      expect(desktop.actions, isEmpty);
    },
  );
}
