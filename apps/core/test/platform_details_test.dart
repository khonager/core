import 'package:core_app/domain/project.dart';
import 'package:core_app/main.dart';
import 'package:core_app/platform/device.dart';
import 'package:core_app/ui/details_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'widget_test.dart' show AndroidTestDevice, library;

class _Desktop extends Device {
  final openedUrls = <String>[];
  @override
  Future<void> open(String url) async {
    openedUrls.add(url);
  }

  @override
  bool get android => false;
  _Desktop({this.x64 = true});
  final bool x64;

  @override
  bool get windows => true;
  @override
  bool get windowsX64 => x64;
  @override
  bool get secureStorage => false;
}

class _Phone extends Device {
  @override
  bool get android => true;
}

void main() {
  test(
    'Android refuses a desktop archive before calling native code',
    () async {
      for (final name in ['game.zip', 'game.tar.gz']) {
        await expectLater(
          _Phone().download(
            'test',
            name,
            'https://example.org/$name',
            'org.example.app',
          ),
          throwsStateError,
        );
      }
    },
  );

  test('missing Android ABI cannot authorize an explicit or pinned split', () {
    Release apk(String filename) => Release({
      'assets': [
        {'name': filename},
      ],
    });
    expect(apk('app-x86_64.apk').matchingApks([], allowUnknown: true), isEmpty);
    expect(
      apk(
        'app.apk',
      ).matchingApks([], singleApkAbis: ['arm64-v8a'], allowUnknown: true),
      isEmpty,
    );
    expect(apk('app-universal.apk').matchingApks([]), hasLength(1));
    expect(apk('app-arm64-v8a.apk').matchingApks(['arm64-v8a']), hasLength(1));
  });

  testWidgets('Windows Core never offers its own APK or stale mobile actions', (
    tester,
  ) async {
    final host = _Desktop();
    final lib = (await tester.runAsync(() => library(device: host)))!;
    addTearDown(lib.dispose);
    final project = lib.projects.firstWhere((p) => p.id == 'core');
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.android),
        home: DetailsScreen(project: project, library: lib),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Download APK'), findsNothing);
    expect(find.text('Android releases'), findsNothing);
    expect(find.text('Automatic updates'), findsNothing);
    expect(
      lib.downloadApks(lib.states['core']!.releases.first, project: project),
      isEmpty,
    );
    expect(find.textContaining('running on Windows'), findsOneWidget);
    lib.installed[project.packageId!] = '1.0.0';
    lib.downloads['core.stable'] = {'phase': 'ready'};
    lib.changed();
    await tester.pumpAndSettle();
    expect(host.openedUrls, isEmpty);
    expect(find.textContaining('APK'), findsNothing);
    expect(find.text('Uninstall'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Android opens the APK route even with a Windows theme', (
    tester,
  ) async {
    final phone = AndroidTestDevice();
    final lib = (await tester.runAsync(() => library(device: phone)))!;
    lib.states['core']!.releases.firstWhere((r) => !r.dev).json['assets'] = [
      for (final name in [
        'app-Windows.zip',
        'app-x86_64.apk',
        'app.tar.gz',
        'app-arm64-v8a.apk',
      ])
        {
          'name': name,
          'browser_download_url':
              'https://github.com/owner/sample/releases/download/v1.2.0/$name',
        },
    ];
    addTearDown(lib.dispose);
    final project = lib.projects.firstWhere((p) => p.id == 'core');
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.windows),
        home: DetailsScreen(project: project, library: lib),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Windows x64'), findsNothing);
    expect(find.text('Automatic updates'), findsOneWidget);
    await tester.ensureVisible(find.text('Install'));
    await tester.tap(find.text('Install'));
    await tester.pumpAndSettle();
    expect(phone.downloadedApks, [('v1.2.0', 'app-arm64-v8a.apk')]);
    expect(phone.downloadedPackage, project.packageId);
    expect(phone.openedUrls, isEmpty);
  });

  testWidgets(
    'unsupported Windows ABI does not fallback to either architecture',
    (tester) async {
      final host = _Desktop(x64: false);
      final lib = (await tester.runAsync(() => library(device: host)))!;
      addTearDown(lib.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: DetailsScreen(
            project: lib.projects.firstWhere((p) => p.id == 'tipstroke'),
            library: lib,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('requires x64'), findsOneWidget);
      expect(find.textContaining('APK'), findsNothing);
      expect(find.textContaining('for Windows'), findsNothing);
      expect(host.openedUrls, isEmpty);
    },
  );

  testWidgets('Windows controller opens only from Devices and starts off', (
    tester,
  ) async {
    final lib = (await tester.runAsync(
      () => library(device: _Desktop(), offline: true),
    ))!;
    addTearDown(lib.dispose);
    await tester.pumpWidget(CoreApp(library: lib));
    await tester.pumpAndSettle();
    expect(find.text('LAN off'), findsNothing);
    await tester.tap(find.text('Devices'));
    await tester.pumpAndSettle();
    expect(find.text('LAN off'), findsOneWidget);
    expect(find.textContaining('This device · Windows'), findsOneWidget);
    expect(find.text('Enable trusted devices'), findsOneWidget);
    expect(find.textContaining('APK'), findsNothing);
    await tester.tap(find.text('Library'));
    await tester.pumpAndSettle();
    expect(find.text('LAN off'), findsNothing);
  });

  test('non-Android calls never turn an APK into a browser download', () async {
    final Device device = _Desktop();
    await expectLater(
      device.download(
        'test',
        'app.apk',
        'https://example.org/app.apk',
        'org.example.app',
      ),
      throwsStateError,
    );
    await expectLater(device.install('test'), throwsStateError);
    expect((device as _Desktop).openedUrls, isEmpty);
  });
}
