import 'dart:convert';
import 'package:core_app/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'widget_test.dart' show library, AndroidTestDevice;
import 'github_test.dart' show release;

const version = '0.1.0-dev.76';
const package = 'dev.khonager.core.dev';
final target = 'sha256:${'a' * 64}';

class Phone extends AndroidTestDevice {
  String phase = 'installing', key = 'core.dev';
  String? digest = target, name = version;
  int generation = 1, attempts = 0;
  bool replace = false;
  @override
  Future<Map<String, dynamic>> status(String id, String? packageId) async => {
    'phase': id == key ? phase : 'none',
    if (packageId == package || id == key) ...{
      'version': name,
      if (name != null) 'identity': '$packageId:$generation',
    },
    if (id == key && phase != 'none') ...{
      'releaseTag': 'dev',
      'targetDigest': target,
      'transferId': 'job$generation',
      if (phase == 'installing') 'installStep': 'confirming',
      if (phase == 'ready')
        'installError':
            'Cancellation requested. Check Android for the final status.',
    },
  };
  @override
  Future<String?> installedDigest(String packageId, String identity) async =>
      digest;
  @override
  Future<bool> retireInstalled(
    String id,
    String pkg,
    String job,
    String identity,
    String hash,
  ) async {
    attempts++;
    if (id != key ||
        identity != '$pkg:$generation' ||
        job != 'job$generation' ||
        hash != target) {
      throw StateError('Incorrect transfer binding');
    }
    if (replace) {
      replace = false;
      generation++;
      digest = null;
      return false;
    }
    phase = 'none';
    return true;
  }
}

void main() {
  testWidgets(
    'Core dev.76 installed and latest has no stale confirmation or cancellation panel',
    (t) async {
      t.view.physicalSize = const Size(430, 940);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final phone = Phone();
      final lib = (await t.runAsync(
        () => library(
          device: phone,
          releaseResponse: (url) async => http.Response(
            jsonEncode([
              release('dev', true, '2026-10-12')
                ..['name'] = 'Core $version'
                ..['assets'][0]['name'] = 'app-arm64-v8a-release.apk',
            ]),
            200,
          ),
        ),
      ))!;
      addTearDown(lib.dispose);
      expect(phone.attempts, 1);
      await t.pumpWidget(CoreApp(library: lib));
      await t.pumpAndSettle();
      await t.tap(find.text('Core').last);
      await t.pumpAndSettle();
      await t.tap(find.text('Development'));
      await t.pumpAndSettle();
      expect(find.textContaining('Installed $version'), findsWidgets);
      expect(find.textContaining('Latest $version'), findsWidgets);
      expect(find.textContaining('Up to date'), findsWidgets);
      await t.drag(find.text('Development'), const Offset(0, -360));
      await t.pumpAndSettle();
      for (final phase in ['ready', 'installing', 'failed', 'downloading']) {
        phone.phase = phase;
        phone.generation++;
        lib.downloads[phone.key] = await phone.status(phone.key, package);
        lib.autoUpdateErrors[phone.key] = 'old error';
        await lib.preferences.setBool('autoUpdate.pending.${phone.key}', true);
        lib.changed();
        await t.pump();
        if (phase == 'ready') {
          expect(find.text('Download ready to install'), findsOneWidget);
        }
        if (phase == 'installing') {
          expect(find.text('Confirm installation in Android'), findsOneWidget);
        }
        if (phase == 'ready') {
          t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
          t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        } else if (phase == 'installing') {
          await t.tap(find.byTooltip('Refresh project'));
        } else {
          await lib.pollDevice();
        }
        await t.pumpAndSettle();
        expect(
          lib.preferences.getBool('autoUpdate.pending.${phone.key}'),
          isNull,
          reason: 'phase=$phase retired=${phone.attempts}',
        );
        expect(lib.autoUpdateErrors[phone.key], isNull);
        for (final label in [
          'Confirm installation',
          'Cancel installation',
          'Cancellation requested',
          'Download ready',
          'Install downloaded APK',
          'Dismiss download',
          'Download failed',
          'Cancel download',
        ]) {
          expect(find.textContaining(label), findsNothing);
        }
      }
      expect(phone.uninstalledPackages, isEmpty);
    },
  );
  test(
    'same label alone, absent package, unreadable or different signed bytes never finish',
    () async {
      final phone = Phone()
        ..phase = 'ready'
        ..digest = null;
      final lib = await library(device: phone);
      addTearDown(lib.dispose);
      phone.digest = 'sha256:${'b' * 64}';
      await lib.pollDevice();
      expect(lib.downloads[phone.key]?['phase'], 'ready');
      phone.name = null;
      phone.digest = target;
      await lib.pollDevice();
      expect(phone.attempts, 0);
      phone.name = version;
      phone.generation++;
      await lib.refresh();
      expect(phone.attempts, 1);
      expect(lib.downloads[phone.key]?['phase'], 'none');
    },
  );
  test('other APK and superseded job are independently reconciled', () async {
    final phone = Phone()
      ..key = 'trans.stable'
      ..replace = true;
    final lib = await library(device: phone);
    addTearDown(lib.dispose);
    expect(lib.downloads[phone.key]?['phase'], 'installing');
    expect(phone.attempts, 1);
    phone.digest = target;
    phone.generation++;
    await lib.pollDevice();
    expect(lib.downloads[phone.key]?['phase'], 'none');
    expect(phone.uninstalledPackages, isEmpty);
  });
}
