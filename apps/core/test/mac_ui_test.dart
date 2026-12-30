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

import 'mac_catalog_test.dart' show feed, game, witness;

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

// Keep network timers outside the widget test's fake clock.
class _UpdatesCatalog extends MacCatalog {
  @override
  bool get recentlyVerified => !stale;

  _UpdatesCatalog(SharedPreferences prefs, http.Client client)
    : super(prefs, client, feed(1, [game(2), witness()]));

  int refreshes = 0;
  @override
  Future<void> refresh({bool force = false}) async {
    if (force) refreshes++;
  }
}

class _Manager extends Fake implements MacManager {
  @override
  final _Feed feed = _Feed();
  @override
  bool stale(String id) => feed.stale;
  @override
  bool recentlyVerified(String id) => !feed.stale;
  @override
  Future<void> refresh({bool force = false}) => feed.refresh(force: force);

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
  String location = '~/Applications/Core Library';
  String nextFolder = '~/Applications/Core Library';
  String? accessError;
  bool rejectFolder = false;
  @override
  bool sessionOnly = false;
  @override
  String get folderLabel => authorized ? location : '';
  @override
  bool get canChangeFolder => downloading == null && !restartRequired;
  @override
  Future<bool> authorize() => _choose('authorize', nextFolder);
  @override
  Future<bool> changeFolder() => _choose('change', nextFolder);
  @override
  Future<bool> useCoreStorage() => _choose('internal', 'Core storage');

  Future<bool> _choose(String action, String path) async {
    actions.add(action);
    if (rejectFolder && action != 'internal') {
      accessError = 'Choose a writable Applications folder or Core storage.';
      changed();
      return false;
    }
    accessError = null;
    authorized = true;
    location = path;
    if (action == 'internal') sessionOnly = false;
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
  String? error(String id) => id == 'access' ? accessError : failure;
  @override
  Future<void> launch(String id) async => actions.add('launch $id');
  @override
  Future<void> install(MacRelease release) async {
    expect(release, same(releases[release.id]));
    if (!authorized && !await authorize()) return;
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
  MacRelease? committed;
  MacInstalled? app;
  final commits = <List<int>>[];
  int launches = 0;

  @override
  Future<void> requireIdle(MacRelease release) async {}

  @override
  Future<MacInstalled?> installed(MacRelease release) async =>
      release.id == committed?.id ? app : null;
  @override
  Future<void> install(
    MacRelease release,
    File archive, {
    bool Function()? isCurrent,
  }) async {
    commits.add(await archive.readAsBytes());
    committed = release;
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
    await Scrollable.ensureVisible(t.element(button), alignment: .5);
    await t.pumpAndSettle();
    await t.tap(button);
    await t.pumpAndSettle();
  }

  Future<void> transfer(
    WidgetTester t,
    MacManager manager,
    String id,
    String label,
  ) async {
    // Real file locks, I/O, streaming and SHA verification run outside fake time.
    await t.runAsync(() async {
      final finished = Completer<void>();
      void onChange() {
        if (!manager.busy(id) && !finished.isCompleted) {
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

  for (final arm64 in [true, false]) {
    testWidgets(
      'CoreApp installs and plays only Gram Witness on ${arm64 ? 'Apple silicon' : 'Intel'}',
      (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = const Size(1280, 900);
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final cache = Directory.systemTemp.createTempSync('core-witness-ui-');
        addTearDown(() => cache.deleteSync(recursive: true));
        const bytes = [80, 75, 3, 4];
        final primary = feed(1, [
          game(),
          {
            ...witness(),
            'size': bytes.length,
            'sha256': sha256.convert(bytes).toString(),
          },
        ]);
        final url = Uri.https(
          'github.com',
          '/khonager/core/releases/download/mac-games-preview-4/GramWitness-1.0.0-macOS-universal.zip',
        );
        final downloads = <http.Request>[];
        final client = MockClient((request) async {
          if (request.url == MacCatalog.endpoint) {
            return http.Response(primary, 200);
          }
          if (request.url == url) {
            downloads.add(request);
            return http.Response.bytes(bytes, 200);
          }
          return http.Response('[]', 200);
        });
        final store = _Store();
        final manager = MacManager(
          MacCatalog(prefs, client, feed(0, [])),
          store: store,
          cache: cache,
          arm64: arm64,
        );
        final device = _Mac(true);
        final library = Library(
          mac: manager,
          github: GitHub(client: client),
          preferences: prefs,
          device: device,
        );
        addTearDown(library.dispose);
        await t.runAsync(() async {
          await library.init();
          await manager.refresh(force: true);
        });
        await t.pumpWidget(CoreApp(library: library));
        await t.pumpAndSettle();
        await press(t, 'Games');
        expect(find.text('Gram'), findsNothing);
        expect(find.text('Gram Witness'), findsOneWidget);
        await press(t, 'Gram Witness');
        expect(find.textContaining('1.0.0 (build 3) ·'), findsOneWidget);
        expect(find.textContaining('ARM64'), findsNothing);
        expect(find.textContaining('Android'), findsNothing);
        expect(find.textContaining('APK'), findsNothing);
        await press(t, 'Stable');
        expect(find.text('Install for macOS'), findsNothing);
        expect(downloads, isEmpty);
        await press(t, 'Development');
        await transfer(t, manager, 'gram-witness', 'Install for macOS');
        expect(downloads.single.headers.containsKey('authorization'), isFalse);
        expect(store.commits, [bytes]);
        expect(store.committed!.bundle, 'GramWitness.app');
        expect(store.committed!.id, 'gram-witness');
        await press(t, 'Play');
        expect(store.launches, 1);
        expect(device.opened, isEmpty);
        expect(manager.available('gram'), isFalse);
        expect(manager.installed('gram'), isNull);
      },
    );

    testWidgets(
      'CoreApp installs Universal UNAI on ${arm64 ? 'Apple silicon' : 'Intel'} through the Mac apps feed',
      (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = const Size(1280, 900);
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final cache = Directory.systemTemp.createTempSync('core-unai-ui-');
        addTearDown(() => cache.deleteSync(recursive: true));

        // Exercise the publisher's release contract with synthetic archive bytes.
        const bytes = [80, 75, 3, 4, 85, 78, 65, 73];
        const tag = 'v0.3.0-dev.3-macos.52297972394.1';
        const name = 'UNAI-0.3.0-dev.3-macOS-universal.zip';
        final url = Uri.https(
          'github.com',
          '/khonager/UNAI/releases/download/$tag/$name',
        );
        final primary = feed(1, [game()]);
        final secondary = feed(1, [
          {
            ...game(3),
            'id': 'unai',
            'repo': 'khonager/UNAI',
            'tag': tag,
            'filename': name,
            'bundle': 'UNAI.app',
            'bundleId': 'de.khonager.unai.macos.dev',
            'executable': 'UNAI',
            'version': '0.3.0',
            'arch': 'universal2',
            'size': bytes.length,
            'sha256': sha256.convert(bytes).toString(),
          },
        ]);
        final downloads = <Uri>[];
        final client = MockClient((request) async {
          if (request.url == MacCatalog.endpoint) {
            return http.Response(primary, 200);
          }
          if (request.url ==
              MacCatalog.endpoint.resolve('macos-apps-v2.json')) {
            return http.Response(secondary, 200);
          }
          if (request.url.host == 'api.github.com' &&
              const {
                'releases',
                'runs',
                'commits',
              }.contains(request.url.pathSegments.last)) {
            return http.Response('[]', 200);
          }
          downloads.add(request.url);
          return request.url == url
              ? http.Response.bytes(bytes, 200)
              : http.Response('', 404);
        });
        final empty = feed(0, []);
        final store = _Store();
        final manager = MacManager(
          MacCatalog(prefs, client, empty),
          apps: MacCatalog.apps(prefs, client, empty),
          store: store,
          cache: cache,
          arm64: arm64,
        );
        final device = _Mac(true);
        final library = Library(
          mac: manager,
          github: GitHub(client: client),
          preferences: prefs,
          device: device,
        );
        addTearDown(library.dispose);
        await t.runAsync(() async {
          await library.init();
          await manager.refresh(force: true);
        });
        expect(
          library.projects.singleWhere((p) => p.id == 'unai').name,
          'UNAI',
        );
        expect(
          library.projects.singleWhere((p) => p.id == 'unai-preview').name,
          'UNAI Preview',
        );
        expect(manager.available('unai-preview'), isFalse);
        final originalGame = manager.release('elemental', true)!;
        await t.pumpWidget(CoreApp(library: library));
        await t.pumpAndSettle();
        await press(t, 'Apps');
        expect(find.text('UNAI'), findsOneWidget);
        expect(find.text('UNAI Preview'), findsNothing);
        await press(t, 'UNAI');
        expect(find.textContaining('0.3.0 (build 3) ·'), findsOneWidget);
        expect(find.textContaining('APK'), findsNothing);
        await press(t, 'Stable');
        expect(find.text('Install for macOS'), findsNothing);
        expect(downloads, isEmpty);
        await press(t, 'Development');
        await transfer(t, manager, 'unai', 'Install for macOS');
        expect(downloads, [url]);
        expect(store.commits, [bytes]);
        final app = store.committed!;
        expect(app.id, 'unai');
        expect(app.arch, 'universal2');
        expect(app.bundleId, 'de.khonager.unai.macos.dev');
        expect(app.bundle, 'UNAI.app');
        expect(app.executable, 'UNAI');
        expect(find.text('Installed 0.3.0 (build 3) · macOS'), findsOneWidget);
        await press(t, 'Open');
        expect(store.launches, 1);
        expect(device.opened, isEmpty);
        expect(manager.installed('unai-preview'), isNull);
        expect(manager.installed('elemental'), isNull);
        expect(manager.release('elemental', true)!.same(originalGame), isTrue);
        await press(t, 'Supported on this device');
        await t.enterText(find.byType(TextField).first, 'UNAI Prev');
        await t.pumpAndSettle();
        await press(t, 'UNAI Preview');
        expect(find.textContaining('No verified macOS build'), findsOneWidget);
        expect(find.textContaining('APK'), findsNothing);
        expect(find.text('Install for macOS'), findsNothing);
        expect(find.text('Open'), findsNothing);
      },
    );

    testWidgets(
      'CoreApp on ${arm64 ? 'Apple silicon' : 'Intel'} filters both Mac feeds by architecture and channel',
      (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = const Size(1280, 1080);
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final primary = feed(1, [
          game(),
          {
            ...game(2),
            'id': 'trans',
            'repo': 'khonager/Trans',
            'tag': 'v3.0.4-dev.424-macos.52286588132.1',
            'version': '3.0.4',
            'build': 424,
            'arch': 'arm64',
            'bundle': 'trans.app',
            'bundleId': 'de.khonager.trans.macos.dev',
            'executable': 'trans',
            'filename': 'Trans-3.0.4-dev.424-macOS-arm64.zip',
          },
          {
            ...game(3),
            'id': 'tipstroke',
            'repo': 'khonager/TipStroke',
            'tag': 'macos-v0.1.3-dev.220582538',
            'version': '0.1.3',
            'build': 220582538,
            'bundle': 'TipStroke.app',
            'bundleId': 'dev.tipstroke.mac',
            'executable': 'TipStroke',
            'filename': 'TipStroke-macOS-universal.zip',
          },
        ]);
        final typesync = {
          ...game(4),
          'id': 'typesync',
          'repo': 'khonager/TypeSync',
          'tag': 'v1.1.22-dev.646-macos.52289864742.1',
          'version': '1.1.22',
          'build': 646,
          'bundle': 'typesync.app',
          'bundleId': 'de.khonager.typesync',
          'executable': 'typesync',
          'filename': 'TypeSync-1.1.22-dev.646-macOS-universal.zip',
        };
        var secondary = feed(0, []);
        final client = MockClient((request) async {
          if (request.url == MacCatalog.endpoint) {
            return http.Response(primary, 200);
          }
          if (request.url == MacCatalog.appsEndpoint) {
            return http.Response(secondary, 200);
          }
          return http.Response('[]', 200);
        });
        final apps = MacCatalog.apps(prefs, client, secondary);
        final manager = MacManager(
          MacCatalog(prefs, client, primary),
          apps: apps,
          store: _Store(),
          arm64: arm64,
        );
        final device = _Mac(true);
        final library = Library(
          mac: manager,
          github: GitHub(client: client),
          preferences: prefs,
          device: device,
        );
        addTearDown(library.dispose);
        await t.runAsync(() async {
          await library.init();
          await manager.refresh(force: true);
        });
        // Put the game and the apps under test at the top of the split view.
        library.projects = [
          for (final id in [
            'elemental',
            'tipstroke',
            'trans',
            'typesync',
            'trace',
            'core',
          ])
            library.projects.singleWhere((p) => p.id == id),
        ];
        await t.pumpWidget(CoreApp(library: library));
        await t.pumpAndSettle();
        expect(find.text('Supported on this device'), findsOneWidget);
        expect(find.text('Element of Survival'), findsOneWidget);
        await press(t, 'Apps');
        expect(find.text('Element of Survival'), findsNothing);
        expect(find.text('TipStroke'), findsOneWidget);
        expect(find.text('Trans'), arm64 ? findsOneWidget : findsNothing);
        expect(find.text('TypeSync'), findsNothing);
        expect(find.text('Trace'), findsNothing);
        expect(manager.release('trans', true)?.arch, arm64 ? 'arm64' : null);
        if (arm64) {
          await press(t, 'Trans');
          expect(find.textContaining('3.0.4 (build 424) ·'), findsOneWidget);
          expect(find.text('Install for macOS'), findsOneWidget);
        } else {
          await press(t, 'Websites');
          await press(t, 'Trans');
          expect(find.text('Install for macOS'), findsNothing);
          await press(t, 'Open website');
          expect(device.opened, ['https://trans.khonager.de']);
          await press(t, 'Apps');
        }
        Future<void> refresh() async {
          await t.ensureVisible(find.byTooltip('Refresh library'));
          await t.pumpAndSettle();
          // The feed clients and persistence were initialized outside fake time.
          await t.runAsync(() async {
            final done = Completer<void>();
            var started = false;
            void listener() {
              started |= library.refreshing;
              if (started && !library.refreshing && !done.isCompleted) {
                done.complete();
              }
            }

            library.addListener(listener);
            try {
              await t.tap(find.byTooltip('Refresh library'));
              await done.future.timeout(const Duration(seconds: 5));
            } finally {
              library.removeListener(listener);
            }
          });
          await t.pumpAndSettle();
        }

        secondary = feed(1, [typesync]);
        await refresh();
        expect(apps.current.revision, 1);
        expect(manager.release('typesync', true)?.arch, 'universal2');
        expect(manager.release('tipstroke', true)?.arch, 'universal2');
        await press(t, 'TypeSync');
        expect(find.textContaining('1.1.22 (build 646) ·'), findsOneWidget);
        expect(find.text('Install for macOS'), findsOneWidget);
        await press(t, 'Stable');
        expect(find.text('Install for macOS'), findsNothing);
        expect(find.textContaining('Select Development'), findsOneWidget);
        await press(t, 'TipStroke');
        expect(
          find.textContaining('0.1.3 (build 220582538) ·'),
          findsOneWidget,
        );
        expect(find.text('Install for macOS'), findsOneWidget);
        await press(t, 'TypeSync');
        expect(find.text('Install for macOS'), findsNothing);
        await press(t, 'Development');
        expect(find.text('Install for macOS'), findsOneWidget);
        secondary = feed(2, [
          typesync,
          {...game(5), 'id': 'unknown-app'},
        ]);
        await refresh();
        expect(apps.stale, isTrue);
        expect(
          find.textContaining('Showing the saved catalog'),
          findsOneWidget,
        );
        expect(apps.current.revision, 1);
        expect(manager.available('unknown-app'), isFalse);
        expect(find.text('Install for macOS'), findsOneWidget);
        await press(t, 'Games');
        await press(t, 'Element of Survival');
        expect(find.textContaining('0.39.0 (build 1) ·'), findsOneWidget);
        expect(find.textContaining('Showing the saved catalog'), findsNothing);
        expect(find.text('Install for macOS'), findsOneWidget);
        expect(find.textContaining('APK'), findsNothing);
        expect(find.text('Install for Windows'), findsNothing);
      },
    );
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
    'Mac can use private storage directly and switch only after confirmation',
    (t) async {
      final manager = _Manager()..authorized = false;
      await show(t, manager, ['core', 'tipstroke']);
      t.view.physicalSize = const Size(570, 540);
      await t.pumpAndSettle();
      expect(find.text('Choose Applications folder'), findsOneWidget);
      await press(t, 'Use Core storage');
      expect(manager.actions, ['internal']);
      expect(find.text('Core storage'), findsOneWidget);
      await t.ensureVisible(find.text('Core').last);
      await t.pumpAndSettle();
      await t.tap(find.text('Core').last);
      await t.pumpAndSettle();
      expect(find.textContaining('To update Core itself'), findsOneWidget);
      expect(find.text('Update Core'), findsNothing);
      await t.pageBack();
      await t.pumpAndSettle();
      await press(t, 'Change folder');
      expect(
        find.textContaining('apps and files stay in Core storage'),
        findsOneWidget,
      );
      expect(find.textContaining('new location'), findsOneWidget);
      expect(find.text('Use Core storage'), findsNothing);
      await press(t, 'Cancel');
      expect(manager.actions, ['internal']);
      expect(find.text('Core storage'), findsOneWidget);
      await press(t, 'Change folder');
      await press(t, 'Choose Applications folder');
      expect(manager.actions, ['internal', 'change']);
      expect(find.text('~/Applications/Core Library'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'Mac shows folder rejection on Install and in the library, then recovers',
    (t) async {
      final manager = _Manager()
        ..authorized = false
        ..rejectFolder = true;
      await show(t, manager, ['tipstroke']);
      t.view.physicalSize = const Size(570, 540);
      await t.pumpAndSettle();
      await press(t, 'TipStroke');
      await press(t, 'Install for macOS');
      expect(manager.actions, ['authorize']);
      expect(find.text(manager.accessError!), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      final error = manager.accessError!;
      expect(find.text(error), findsOneWidget);
      await press(t, 'Use Core storage');
      expect(find.text(error), findsNothing);
      await press(t, 'TipStroke');
      await press(t, 'Install for macOS');
      expect(manager.actions, ['authorize', 'internal', 'install tipstroke']);
      expect(find.textContaining('25%'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'Mac keeps current session on bad change and offers private storage',
    (t) async {
      final manager = _Manager()
        ..sessionOnly = true
        ..rejectFolder = true;
      await show(t, manager, ['tipstroke']);
      expect(
        find.textContaining('Access lasts until you quit'),
        findsOneWidget,
      );
      await press(t, 'Change folder');
      await press(t, 'Choose Applications folder');
      expect(find.text('~/Applications/Core Library'), findsOneWidget);
      expect(find.text(manager.accessError!), findsOneWidget);
      await press(t, 'Change folder');
      await press(t, 'Use Core storage');
      expect(manager.actions, ['change', 'internal']);
      expect(find.text('Core storage'), findsOneWidget);
      expect(find.textContaining('Access lasts until you quit'), findsNothing);
      await press(t, 'TipStroke');
      await press(t, 'Install for macOS');
      final change = find.widgetWithText(TextButton, 'Change folder');
      expect(t.widget<TextButton>(change).onPressed, isNull);
      await press(t, 'Cancel');
      expect(t.widget<TextButton>(change).onPressed, isNotNull);
    },
  );

  testWidgets(
    'Mac self-update follows the selected shared Applications folder',
    (t) async {
      final manager = _Manager()..nextFolder = '/Applications/Core Library';
      await show(t, manager, ['core']);
      await press(t, 'Change folder');
      await press(t, 'Choose Applications folder');
      expect(find.text('/Applications/Core Library'), findsOneWidget);
      await t.tap(find.text('Core').last);
      await t.pumpAndSettle();
      expect(
        find.textContaining('move Core.app to /Applications'),
        findsOneWidget,
      );
      expect(find.text('Update Core'), findsNothing);
      manager.local['core'] = MacInstalled(version: '0.1.0', build: 1);
      manager.changed();
      await t.pumpAndSettle();
      await press(t, 'Update Core');
      manager.downloading = null;
      manager.restartRequired = true;
      manager.changed();
      await t.pumpAndSettle();
      expect(
        find.textContaining('reopen /Applications/Core.app'),
        findsOneWidget,
      );
      expect(find.textContaining('~/Applications/Core.app'), findsNothing);
      expect(manager.actions, ['change', 'install core']);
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
      await transfer(t, manager, 'elemental', 'Install for macOS');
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
      await transfer(t, manager, 'elemental', 'Update for macOS');
      expect(store.commits, hasLength(1));
      expect(manager.error('elemental'), isNotNull);
      expect(find.text('Installed 0.38.0 (build 1) · macOS'), findsOneWidget);
      await press(t, 'Play');
      expect(store.launches, 1);
      damaged = false;
      await transfer(t, manager, 'elemental', 'Update for macOS');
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

  testWidgets(
    'CoreApp opens Updates for installed Mac apps on the chosen channel',
    (t) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final requests = <Uri>[];
      final client = MockClient((request) async {
        requests.add(request.url);
        return http.Response('', 404);
      });
      final store = _Store()
        ..committed = MacRelease.decode(game())
        ..app = const MacInstalled(version: '0.38.0', build: 1);
      final catalog = _UpdatesCatalog(prefs, client);
      final manager = MacManager(catalog, store: store);
      final library = Library(
        mac: manager,
        github: GitHub(client: client),
        preferences: prefs,
        device: _Mac(true),
      );
      addTearDown(library.dispose);
      library.projects = all.where((p) => manager.available(p.id)).toList();
      for (final p in library.projects) {
        library.states[p.id] = ProjectState();
      }
      final eos = library.projects.singleWhere((p) => p.id == 'elemental');
      await t.pumpWidget(CoreApp(library: library));
      await t.pumpAndSettle();
      expect(find.text('Devices'), findsOneWidget);
      final badge = find.byKey(const ValueKey('mac-updates-available'));
      expect(badge, findsNothing);
      manager.addListener(library.changed);
      await manager.inspect();
      await t.pumpAndSettle();
      expect(badge, findsOneWidget);
      catalog.stale = true;
      await manager.refresh();
      await t.pumpAndSettle();
      expect(badge, findsNothing);
      catalog.stale = false;
      await manager.refresh();
      await t.pumpAndSettle();
      expect(badge, findsOneWidget);
      await press(t, 'Updates');
      expect(find.text('1 update available'), findsOneWidget);
      expect(find.text('Element of Survival'), findsOneWidget);
      expect(find.textContaining('0.38.0 to 0.39.0'), findsOneWidget);
      expect(find.text('Gram Witness'), findsNothing);
      expect(find.text('Update all'), findsOneWidget);
      expect(find.text('Update'), findsOneWidget);
      await library.rememberChannel(eos, false);
      await t.tap(find.byTooltip('Check for updates'));
      await t.pumpAndSettle();
      expect(find.text('You’re up to date'), findsOneWidget);
      expect(find.text('Update all'), findsNothing);
      expect(catalog.refreshes, 2);
      expect(requests, isEmpty);
      expect(store.commits, isEmpty);
      await t.pageBack();
      await t.pumpAndSettle();
      expect(find.text('Devices'), findsOneWidget);
      expect(badge, findsNothing);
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
