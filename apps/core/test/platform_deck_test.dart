import 'dart:io';

import 'package:core_app/data/core_updater.dart';
import 'package:core_app/data/github.dart';
import 'package:core_app/data/library.dart';
import 'package:core_app/domain/project.dart';
import 'package:core_app/platform/device.dart';
import 'package:core_app/platform/linux_archive.dart';
import 'package:core_app/platform/linux_self_update.dart';
import 'package:core_app/platform/linux_store.dart';
import 'package:core_app/ui/catalog_session.dart';
import 'package:core_app/ui/linux_home.dart';
import 'package:core_app/ui/paired_devices.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Stop at the native installer boundary. Never unpack or launch the fixture.
class _Store extends LinuxStore {
  _Store(Directory root) : super(dataHome: root.path);

  final archives = <String>[];
  Map<String, dynamic>? receipt;

  @override
  Future<Map<String, dynamic>?> localEntry(String id) async => receipt;

  @override
  Future<bool> running(String id) async => false;

  @override
  Future<void> install({
    required String id,
    required String name,
    required String executable,
    required List<String> requiredFiles,
    required File archive,
    LinuxDelta? delta,
    String? runnerDigest,
    String? expectedBaseDigest,
    required String digest,
    required int size,
    required String version,
    required bool dev,
    required String? sha,
    required bool Function() cancelled,
    bool requireEmpty = false,
    bool repairDevelopment = false,
    ({String version, String digest})? expectedDevelopment,
  }) async {
    archives.add(archive.path);
    receipt = {
      'id': id,
      'version': version,
      'dev': dev,
      'digest': digest,
      'executable': executable,
    };
  }
}

void main() {
  testWidgets(
    'Offline Deck installs only the pinned Linux tar and keeps Play after Devices',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});
      final root = Directory.systemTemp.createTempSync('core-deck-');
      addTearDown(() => root.deleteSync(recursive: true));
      final store = _Store(root);
      final paths = <String>[];
      final client = MockClient((request) async {
        paths.add(request.url.path);
        throw const SocketException('Offline');
      });
      final library = Library(
        preferences: await SharedPreferences.getInstance(),
        github: GitHub(client: client),
        device: Device(),
      );
      addTearDown(library.dispose);
      const bytes = [1, 2, 3];
      final digest = 'sha256:${sha256.convert(bytes)}';
      final project = Project(
        id: 'elemental',
        name: 'Deck fixture',
        description: 'Mixed platform release',
        repository: 'khonager/core',
        packageId: 'example.fixture',
        windowsAsset: 'v1.2.0/Fixture-Windows-x86_64.zip',
        linuxX64: {
          'schema': 1,
          'private': false,
          'asset': 'Fixture-v{version}-Linux.tar.gz',
          'executable': 'Fixture-v{version}/game',
          'files': ['Fixture-v{version}/game.pck'],
          'developmentFeed': {
            'version': '1.2.0',
            'size': bytes.length,
            'digest': digest,
          },
        },
      );
      library.projects = [project];
      library.states[project.id] = ProjectState();
      for (final name in [
        'Fixture-Android.apk',
        'Fixture-Windows-x86_64.zip',
      ]) {
        File('${root.path}/$name').writeAsBytesSync(bytes);
      }
      await tester.pumpWidget(
        MaterialApp(
          home: GameLibrary(
            library: library,
            projects: library.projects,
            offline: root,
            cache: root,
            store: store,
            updater: CoreUpdater(
              cache: root,
              installer: LinuxSelfUpdate(home: ''),
              publicGitHub: GitHub(client: client),
            ),
          ),
        ),
      );
      try {
        await tester.pumpAndSettle();
        expect(find.text('Install'), findsNothing);
        expect(find.textContaining('Windows'), findsNothing);
        expect(find.textContaining('APK'), findsNothing);
        expect(find.byType(PairedDevices), findsNothing);
        final tar = File('${root.path}/Fixture-v1.2-Linux.tar.gz');
        tar.writeAsBytesSync(bytes);
        await tester.tap(find.text('Check again'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Included offline'), findsOneWidget);
        expect(store.archives, isEmpty);
        await tester.tap(find.text('Install'));
        await tester.pumpAndSettle();
        expect(store.archives, [tar.path]);
        expect(store.receipt, {
          'id': project.id,
          'version': '1.2.0',
          'dev': true,
          'digest': digest,
          'executable': 'Fixture-v1.2/game',
        });
        expect(find.text('Play'), findsOneWidget);
        expect(find.byType(PairedDevices), findsNothing);
        await tester.tap(find.text('Devices'));
        await tester.pumpAndSettle();
        expect(find.byType(PairedDevices), findsOneWidget);
        expect(find.byType(CatalogSession), findsNothing);
        expect(find.text('Receive one request'), findsNothing);
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.byType(PairedDevices), findsNothing);
        expect(find.text('Play'), findsOneWidget);
        expect(store.archives, [tar.path]);
        expect(tar.existsSync(), isTrue);
        expect(paths, everyElement('/repos/khonager/core/releases'));
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
      }
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );
}
