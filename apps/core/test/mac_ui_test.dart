import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:core_app/data/game_catalog.dart';
import 'package:core_app/data/github.dart';
import 'package:core_app/data/library.dart';
import 'package:core_app/data/mac_manager.dart';
import 'package:core_app/domain/mac_release.dart';
import 'package:core_app/domain/project.dart';
import 'package:core_app/main.dart';
import 'package:core_app/platform/device.dart';
import 'package:core_app/platform/mac_store_stub.dart'
    if (dart.library.io) 'package:core_app/platform/mac_store.dart'
    show MacStore;
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Mac extends Device {
  _Mac(this.macSupported);
  @override
  final bool macSupported;
  @override
  bool get mac => true;
  @override
  TargetPlatform get host => TargetPlatform.macOS;
  @override
  bool get android => false;
  @override
  bool get windows => false;
  @override
  bool get linux => false;
  @override
  bool get secureStorage => false;
  final opened = <String>[];
  @override
  Future<void> open(String url) async => opened.add(url);
}

class _Release extends Fake implements MacRelease {
  _Release(this.id, this.version, this.build);
  @override
  final String id, version;
  @override
  final int build;
  @override
  int get size => 1024000;
  @override
  String get channel => 'development';
  @override
  bool get self => id == 'core';
}

class _Feed extends Fake implements MacCatalog {
  @override
  bool stale = false;
  int refreshes = 0;
  @override
  Future<void> refresh({bool force = false}) async {
    if (force) refreshes++;
  }
}

class _Manager extends Fake implements MacManager {
  @override
  final _Feed feed = _Feed();
  final releases = {
    'core': _Release('core', '0.1.0', 2),
    'elemental': _Release('elemental', '0.39.0', 2),
    'shadow-strike-arena': _Release('shadow-strike-arena', '0.5.4', 2),
    'tipstroke': _Release('tipstroke', '2.0.0', 2),
  };
  final local = <String, MacInstalled>{};
  final actions = <String>[];
  String? downloading, failure;
  late VoidCallback changed;
  @override
  bool restartRequired = false;
  @override
  bool authorized = true;
  @override
  Future<bool> authorize() async {
    actions.add('authorize');
    authorized = true;
    changed();
    return true;
  }

  @override
  MacRelease? release(String id, bool dev) => dev ? releases[id] : null;
  @override
  MacInstalled? installed(String id) => local[id];
  @override
  bool available(String id) =>
      releases.containsKey(id) || local.containsKey(id);
  @override
  bool busy(String id) => id == downloading;
  @override
  double? progress(String id) => busy(id) ? .25 : null;
  @override
  String? error(String id) => id == 'access' ? null : failure;
  @override
  Future<void> launch(String id) async => actions.add('launch $id');
  @override
  Future<void> install(MacRelease release) async {
    expect(release, same(releases[release.id]));
    actions.add('install ${release.id}');
    downloading = release.id;
    changed();
  }

  @override
  void cancel(String id) {
    actions.add('cancel $id');
    downloading = null;
    changed();
  }

  @override
  Future<void> inspect() async {}
  @override
  void dispose() {}
}

// Replace only the native installation boundary for the HTTP and catalog test.
class _Store extends Fake implements MacStore {
  MacInstalled? app;
  final commits = <List<int>>[];
  int launches = 0;

  @override
  Future<MacInstalled?> installed(MacRelease release) async => app;
  @override
  Future<void> install(
    MacRelease release,
    File archive, {
    bool Function()? isCurrent,
  }) async {
    commits.add(await archive.readAsBytes());
    app = MacInstalled(version: release.version, build: release.build);
  }

  @override
  Future<void> launch(MacRelease release) async => launches++;
}

void main() {
  final all =
      (jsonDecode(File('assets/catalog.json').readAsStringSync()) as List)
          .cast<Map<String, dynamic>>()
          .map(Project.fromJson)
          .toList();

  Future<Library> show(
    WidgetTester t,
    _Manager m,
    List<String> ids, {
    bool supported = true,
    bool reset = true,
  }) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(1280, 900);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    if (reset) {
      SharedPreferences.setMockInitialValues({});
    } else {
      SharedPreferences.resetStatic();
    }
    final lib = Library(
      preferences: await SharedPreferences.getInstance(),
      github: GitHub(client: MockClient((r) async => http.Response('[]', 200))),
      device: _Mac(supported),
      mac: m,
    );
    addTearDown(lib.dispose);
    m.changed = lib.changed;
    lib.projects = [for (final id in ids) all.firstWhere((p) => p.id == id)];
    for (final p in lib.projects) {
      lib.states[p.id] = ProjectState();
    }
    await t.pumpWidget(CoreApp(key: UniqueKey(), library: lib));
    await t.pumpAndSettle();
    return lib;
  }

  Future<void> press(WidgetTester t, String text) async {
    final button = find.text(text).first;
    await t.ensureVisible(button);
    await t.tap(button);
    await t.pumpAndSettle();
  }

  testWidgets(
    'Mac filters verified games, apps and websites using local support',
    (t) async {
      final lib = await show(t, _Manager(), [
        'tipstroke',
        'trace',
        'elemental',
        'website',
        'shadow-strike-arena',
      ]);
      expect(find.text('Supported on this device'), findsOneWidget);
      expect(find.text('Trace'), findsNothing);
      await press(t, 'Apps');
      expect(find.text('TipStroke'), findsOneWidget);
      expect(find.text('Element of Survival'), findsNothing);
      await press(t, 'Games');
      expect(find.text('TipStroke'), findsNothing);
      expect(find.text('ShadowStrikeArena'), findsOneWidget);
      await press(t, 'Element of Survival');
      expect(find.textContaining('0.39.0 (build 2) ·'), findsOneWidget);
      expect(
        find.textContaining(RegExp('APK|Windows|Android|Steam Deck')),
        findsNothing,
      );
      await press(t, 'Websites');
      await press(t, 'Khonager');
      await press(t, 'Open website');
      expect((lib.device as _Mac).opened, ['https://khonager.de']);
      expect(find.text('Install for macOS'), findsNothing);
      await press(t, 'Apps');
      await press(t, 'Supported on this device');
      await press(t, 'Trace');
      expect(find.textContaining('No verified macOS build'), findsOneWidget);
      expect(find.text('Install for macOS'), findsNothing);
    },
  );

  testWidgets(
    'Mac channel survives a refresh and restart independently per project',
    (t) async {
      const ids = ['shadow-strike-arena', 'tipstroke'];
      final manager = _Manager();
      final lib = await show(t, manager, ids);
      await press(t, 'ShadowStrikeArena');
      expect(find.text('Install for macOS'), findsOneWidget);
      expect(find.text('Download for macOS'), findsNothing);
      expect(find.textContaining('Gatekeeper'), findsOneWidget);
      await press(t, 'Stable');
      expect(find.text('Install for macOS'), findsNothing);
      await t.tap(find.byTooltip('Refresh project'));
      await t.pumpAndSettle();
      expect(manager.feed.refreshes, 1);
      expect(find.textContaining('Select Development'), findsOneWidget);
      await press(t, 'TipStroke');
      expect(find.text('Install for macOS'), findsOneWidget);
      expect((lib.device as _Mac).opened, isEmpty);
      await show(t, _Manager(), ids, reset: false);
      await press(t, 'ShadowStrikeArena');
      expect(find.textContaining('Select Development'), findsOneWidget);
      await press(t, 'Development');
      await show(t, _Manager(), ids, reset: false);
      await press(t, 'ShadowStrikeArena');
      expect(find.text('Install for macOS'), findsOneWidget);
    },
  );

  testWidgets(
    'Mac install progress, cancellation, update, error and offline Play',
    (t) async {
      final manager = _Manager();
      await show(t, manager, ['elemental']);
      await press(t, 'Element of Survival');
      await press(t, 'Install for macOS');
      expect(find.textContaining('25%'), findsOneWidget);
      await press(t, 'Cancel');
      manager.local['elemental'] = MacInstalled(version: '0.38.0', build: 1);
      manager.changed();
      await t.pumpAndSettle();
      await press(t, 'Update for macOS');
      manager.downloading = null;
      manager.failure = 'Install failed';
      manager.feed.stale = true;
      manager.changed();
      await t.pumpAndSettle();
      expect(find.text('Install failed'), findsOneWidget);
      expect(find.text('Installed 0.38.0 (build 1) · macOS'), findsOneWidget);
      expect(find.textContaining('saved catalog'), findsOneWidget);
      await press(t, 'Stable');
      expect(find.text('Update for macOS'), findsNothing);
      await press(t, 'Play');
      expect(manager.actions, [
        'install elemental',
        'cancel elemental',
        'install elemental',
        'launch elemental',
      ]);
    },
  );

  testWidgets(
    'Mac keeps newer app, requires explicit self-update and shows restart',
    (t) async {
      final manager = _Manager();
      manager.local['tipstroke'] = MacInstalled(version: '3.0.0', build: 3);
      manager.local['core'] = MacInstalled(version: '0.1.0', build: 1);
      await show(t, manager, ['tipstroke', 'core']);
      await press(t, 'TipStroke');
      expect(find.text('Update for macOS'), findsNothing);
      await press(t, 'Open');
      await t.tap(find.text('Core').last);
      await t.pumpAndSettle();
      expect(manager.actions, ['launch tipstroke']);
      await press(t, 'Update Core');
      expect(manager.actions.last, 'install core');
      manager.downloading = null;
      manager.restartRequired = true;
      manager.changed();
      await t.pumpAndSettle();
      expect(find.textContaining('~/Applications/Core.app'), findsOneWidget);
      expect(find.text('Update Core'), findsNothing);
    },
  );

  testWidgets(
    'Mac folder access and a delayed first catalog require no automatic install',
    (t) async {
      final manager = _Manager()..authorized = false;
      final core = manager.releases.remove('core')!;
      await show(t, manager, ['core']);
      expect(manager.actions, isEmpty);
      await press(t, 'Choose Applications folder');
      expect(manager.actions, ['authorize']);
      expect(find.text('Choose Applications folder'), findsNothing);
      await t.tap(find.text('Core').last);
      await t.pumpAndSettle();
      manager.releases['core'] = core;
      manager.changed();
      await t.pumpAndSettle();
      expect(
        find.textContaining('move Core.app to ~/Applications'),
        findsOneWidget,
      );
      expect(find.text('Update Core'), findsNothing);
      expect(manager.actions, ['authorize']);
    },
  );

  testWidgets(
    'A narrow macOS window uses managed game controls and returns to the list',
    (t) async {
      final manager = _Manager();
      await show(t, manager, ['pocket-parade', 'shadow-strike-arena']);
      t.view.physicalSize = const Size(570, 540);
      await t.pumpAndSettle();
      await press(t, 'ShadowStrikeArena');
      expect(find.text('Install for macOS'), findsOneWidget);
      expect(find.textContaining('Android'), findsNothing);
      await t.pageBack();
      await t.pumpAndSettle();
      expect(find.text('Supported on this device'), findsOneWidget);
    },
  );

  testWidgets(
    'CoreApp delivers only verified Mac bytes and keeps Play after a bad update',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(1280, 900);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final cache = Directory.systemTemp.createTempSync('core-mac-ui-');
      addTearDown(() => cache.deleteSync(recursive: true));
      var revision = 1;
      var damaged = false;
      final downloads = <http.Request>[];
      final client = MockClient((request) async {
        final payload = [80, 75, 3, revision];
        final version = revision == 1 ? '0.38.0' : '0.39.0';
        final filename = 'Elemental-$version-macOS-universal.zip';
        final tag = 'mac-games-preview-$revision';
        if (request.url == MacCatalog.endpoint) {
          return http.Response(
            jsonEncode({
              'schema': 'core-macos-1',
              'revision': revision,
              'releases': [
                {
                  'id': 'elemental',
                  'repo': 'khonager/core',
                  'tag': tag,
                  'filename': filename,
                  'bundle': 'Elemental.app',
                  'bundleId': 'org.khonager.elemental',
                  'executable': 'Elemental',
                  'channel': 'development',
                  'arch': 'universal2',
                  'version': version,
                  'build': revision,
                  'commit': 'a' * 40,
                  'size': payload.length,
                  'sha256': sha256.convert(payload).toString(),
                  'assetId': 100 + revision,
                },
              ],
            }),
            200,
          );
        }
        if (request.url ==
            Uri.https(
              'github.com',
              '/khonager/core/releases/download/$tag/$filename',
            )) {
          downloads.add(request);
          return http.Response.bytes(damaged ? [80, 75, 3, 0] : payload, 200);
        }
        return http.Response('[]', 200);
      });
      final store = _Store();
      final manager = MacManager(
        MacCatalog(
          prefs,
          client,
          '{"schema":"core-macos-1","revision":0,"releases":[]}',
        ),
        store: store,
        cache: cache,
      );
      final library = Library(
        mac: manager,
        github: GitHub(client: client),
        preferences: prefs,
        device: _Mac(true),
      );
      addTearDown(library.dispose);
      await t.runAsync(() async {
        await library.init();
        await manager.feed.refresh();
      });
      await t.pumpWidget(CoreApp(library: library));
      await t.pumpAndSettle();
      await press(t, 'Games');
      await press(t, 'Element of Survival');
      Future<void> transfer(String label) async {
        // Real file locks, I/O, streaming and SHA verification run outside fake time.
        await t.runAsync(() async {
          final finished = Completer<void>();
          void onChange() {
            if (!manager.busy('elemental') && !finished.isCompleted) {
              finished.complete();
            }
          }

          manager.addListener(onChange);
          try {
            await t.tap(find.text(label));
            await finished.future.timeout(const Duration(seconds: 5));
          } finally {
            manager.removeListener(onChange);
          }
        });
        await t.pumpAndSettle();
      }

      await transfer('Install for macOS');
      expect(store.commits, [
        [80, 75, 3, 1],
      ]);
      damaged = true;
      revision++;
      await t.runAsync(() async {
        await t.tap(find.byTooltip('Refresh library'));
        await manager.feed.refresh();
      });
      await t.pump(const Duration(milliseconds: 300));
      expect(library.refreshing, false);
      expect(manager.feed.current.revision, 2);
      await t.pumpAndSettle(
        const Duration(milliseconds: 100),
        EnginePhase.sendSemanticsUpdate,
        const Duration(seconds: 3),
      );
      await transfer('Update for macOS');
      expect(store.commits, hasLength(1));
      expect(manager.error('elemental'), isNotNull);
      expect(find.text('Installed 0.38.0 (build 1) · macOS'), findsOneWidget);
      await press(t, 'Play');
      expect(store.launches, 1);
      damaged = false;
      await transfer('Update for macOS');
      expect(store.commits.last, [80, 75, 3, 2]);
      expect(downloads, hasLength(3));
      expect(
        downloads.every((r) => !r.headers.containsKey('authorization')),
        isTrue,
      );
      expect(manager.error('elemental'), isNull);
      expect(find.text('Installed 0.39.0 (build 2) · macOS'), findsOneWidget);
      expect(find.text('Update for macOS'), findsNothing);
      expect(find.textContaining('Stable: Installed'), findsNothing);
    },
  );

  testWidgets('Unrecognized Mac architecture offers no installer', (t) async {
    final manager = _Manager();
    await show(t, manager, ['elemental'], supported: false);
    expect(find.text('Element of Survival'), findsNothing);
    await press(t, 'Supported on this device');
    await press(t, 'Element of Survival');
    expect(find.textContaining('Apple silicon'), findsOneWidget);
    expect(find.text('Install for macOS'), findsNothing);
    expect(manager.actions, isEmpty);
  });
}
