import 'dart:convert';
import 'dart:io';
import 'package:core_app/data/game_catalog.dart';
import 'package:core_app/data/github.dart';
import 'package:core_app/data/library.dart';
import 'package:core_app/data/update_queue.dart';
import 'package:core_app/data/windows_update_badge.dart';
import 'package:core_app/data/windows_updates.dart';
import 'package:core_app/domain/project.dart';
import 'package:core_app/platform/catalog_link.dart' show Item;
import 'package:core_app/ui/linux_home.dart';
import 'package:core_app/ui/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/windows_update_fakes.dart';

void _checkBadge(String id, Item item, String version, String asset) {
  final gram = item == Item.gram;
  testWidgets(
    '$id quiet red badge respects installed channel, foreground, coalescing and no installer side effects',
    (t) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final raw = File('assets/$asset').readAsStringSync();
      final requests = <http.BaseRequest>[];
      var fail = false;
      final httpClient = MockClient.streaming((r, _) async {
        requests.add(r);

        if (fail) return http.StreamedResponse(const Stream.empty(), 429);
        if (r.headers['If-None-Match'] == '"ok"') {
          return http.StreamedResponse(const Stream.empty(), 304);
        }
        return http.StreamedResponse(
          Stream.value(utf8.encode(raw)),
          200,
          headers: {'etag': '"ok"'},
        );
      });
      final feed = gram
          ? GameCatalog.gram(prefs, httpClient, raw)
          : GameCatalog(prefs, httpClient, raw);

      final library = Library(
        preferences: prefs,
        github: GitHub(client: httpClient),
        device: TestWindowsDevice(),
        gameCatalog: gram ? null : feed,
        gramGames: gram ? feed : null,
      );
      final games = TestWindowsGames(library)..versions.clear();
      library.projects =
          (jsonDecode(File('assets/catalog.json').readAsStringSync()) as List)
              .cast<Map<String, dynamic>>()
              .map(Project.fromJson)
              .map((p) => p.windowsReleaseProject)
              .toList();
      library.updates = UpdateQueue(
        WindowsUpdates(library, manager: TestWindowsGames(library)),
        (_, _, _) async => false,
      );
      final p = library.projects.singleWhere((p) => p.id == id);
      var idle = true;
      final watch = WindowsUpdateBadge(
        library,
        source: WindowsUpdates(library, manager: games, idle: (_) => idle),
      );
      try {
        watch.didChangeAppLifecycleState(AppLifecycleState.resumed);
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              bottomNavigationBar: NavigationBar(
                destinations: [
                  const NavigationDestination(
                    icon: Icon(Icons.apps),
                    label: 'Library',
                  ),
                  NavigationDestination(
                    icon: WindowsUpdateIcon(watch),
                    label: 'Updates',
                  ),
                ],
              ),
            ),
          ),
        );
        Future<void> tick() async {
          await t.pump(const Duration(seconds: 1));
          await t.pump();
        }

        await tick();
        expect(watch.value, false);
        expect(requests, isEmpty);
        await t.runAsync(() => feed.refresh());
        expect(feed.stale, false);
        games.versions[item] = version;
        await library.rememberChannel(p, false);
        await tick();
        expect(watch.value, false);
        await library.rememberChannel(p, true);
        await tick();
        expect(watch.value, true);
        expect(find.byType(Badge), findsOneWidget);
        expect(find.byType(SnackBar), findsNothing);
        expect(library.updates!.rows, isEmpty);
        for (var i = 0; i < 20; i++) {
          library.changed();
        }
        await tick();
        expect(requests, hasLength(1));
        watch.didChangeAppLifecycleState(AppLifecycleState.paused);
        games.versions.clear();
        await t.pump(const Duration(hours: 3));
        expect(requests, hasLength(1));
        watch.didChangeAppLifecycleState(AppLifecycleState.resumed);
        await tick();
        expect(watch.value, false);
        expect(find.byType(Badge), findsNothing);
        games.versions[item] = version;
        idle = false;
        await library.rememberChannel(p, false);
        await library.rememberChannel(p, true);
        await tick();
        expect(watch.value, false);
        idle = true;
        fail = true;
        await t.runAsync(() => feed.refresh(force: true));
        await t.pump(const Duration(minutes: 15));
        expect(feed.stale, true);
        expect(watch.value, false);
        final count = requests.length;
        await t.pump(const Duration(minutes: 28));
        expect(requests.length, count);
        fail = false;
        await t.runAsync(() => feed.refresh(force: true));
        expect(requests.last.headers['If-None-Match'], '"ok"');
        expect(feed.stale, false);
        await library.updates!.scan(refresh: false);
        await tick();
        expect(watch.value, true);
        for (final r in requests) {
          expect(r.headers['Authorization'], isNull);
          expect(
            r.url,
            gram ? GameCatalog.endpoint.resolve(asset) : GameCatalog.endpoint,
          );
        }
        expect(games.calls, isEmpty);
        expect(library.updates!.running, false);
        expect(library.updates!.scanning, false);
      } finally {
        await t.pumpWidget(const SizedBox.shrink());
        watch.dispose();
        library.dispose();
      }
    },
  );
}

void main() {
  _checkBadge('shadow-strike-arena', Item.shadow, '0.5.1', 'games-v1.json');
  _checkBadge('gram', Item.gram, '0.1.1', 'gram-v1.json');
  testWidgets(
    'Windows Library badge opens Updates and clears on channel change or successful install',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(1200, 800);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final mainRaw = File('assets/games-v1.json').readAsStringSync();
      final extraRaw = File('assets/extra-v1.json').readAsStringSync();
      final network = <Uri>[];
      final main = GameCatalog.endpoint;
      final extra = main.resolve('extra-v1.json');
      final client = MockClient.streaming((r, _) async {
        network.add(r.url);
        if (r.headers['Authorization'] != null) {
          throw StateError('Authenticated');
        }
        if (r.url == extra) {
          return http.StreamedResponse(
            Stream.value(const <int>[]),
            429,
            headers: {'retry-after': '3600'},
          );
        }
        if (r.url != main) throw StateError('Wrong feed');
        return http.StreamedResponse(
          Stream.value(utf8.encode(mainRaw)),
          200,
          headers: {'etag': '"m"'},
        );
      });
      final feed = GameCatalog(prefs, client, mainRaw);
      final others = GameCatalog.extra(prefs, client, extraRaw);
      final lib = Library(
        preferences: prefs,
        github: GitHub(client: client),
        device: TestWindowsDevice(),
        gameCatalog: feed,
        extraGames: others,
      );
      lib.projects =
          (jsonDecode(File('assets/catalog.json').readAsStringSync()) as List)
              .cast<Map<String, dynamic>>()
              .map(Project.fromJson)
              .map((p) => p.windowsReleaseProject)
              .where(
                (p) => const {
                  'elemental',
                  'shadow-strike-arena',
                  'odd-shift',
                  'glowferry',
                  'tipstroke',
                }.contains(p.id),
              )
              .toList();
      for (final p in lib.projects) {
        lib.states[p.id] = ProjectState();
      }
      final shadow = lib.projects.singleWhere(
        (p) => p.id == 'shadow-strike-arena',
      );
      final glow = lib.projects.singleWhere((p) => p.id == 'glowferry');
      await lib.rememberChannel(shadow, true);
      await lib.rememberChannel(glow, true);
      final games = TestWindowsGames(lib)..versions.clear();
      final scan = TestWindowsGames(lib)..versions.clear();
      WindowsUpdates source(TestWindowsGames g) =>
          WindowsUpdates(lib, manager: g, idle: (_) => true);
      lib.updates = UpdateQueue(source(games), (_, _, _) async => false);
      final page = MaterialApp(
        theme: coreTheme(),
        home: coreHome(lib, windowsInventory: source(scan)),
      );
      Future<void> tick() async {
        await t.pump(const Duration(seconds: 1));
        await t.pumpAndSettle();
      }

      try {
        await t.pumpWidget(page);
        await tick();
        expect(find.byType(Badge), findsNothing);
        expect(network, isEmpty);
        await t.runAsync(() => others.refresh());
        for (final g in [games, scan]) {
          g.versions[Item.shadow] = '0.5.1';
          g.versions[Item.glowferry] = '0.1.0';
        }
        await lib.rememberChannel(shadow, false);
        await tick();
        expect(find.byType(Badge), findsNothing);
        expect(network, [extra]);
        await t.runAsync(() => feed.refresh());
        await lib.rememberChannel(shadow, true);
        await tick();
        expect(network, [extra, main]);
        expect(others.stale, isTrue);
        await tick();
        expect(find.byType(Badge), findsOneWidget);
        expect(find.byType(SnackBar), findsNothing);
        expect(lib.updates!.rows, isEmpty);
        expect(games.calls, isEmpty);
        expect(scan.calls, isEmpty);
        await t.tap(find.text('Updates'));
        for (var i = 0; i < 8; i++) {
          await t.pump(const Duration(milliseconds: 100));
          await t.runAsync(() => Future<void>.delayed(Duration.zero));
        }
        expect(
          lib.updates!.scanning,
          isFalse,
          reason: 'checked ${network.length} requests, stale=${feed.stale}',
        );
        expect(
          lib.updates!.rows.any(
            (row) => row.item.id == shadow.id && row.eligible,
          ),
          isTrue,
        );
        expect(
          lib.updates!.rows.any((row) => row.item.id == 'elemental'),
          isFalse,
        );
        expect(games.calls, isEmpty);
        await t.tap(find.text('Library').last);
        await tick();
        await lib.rememberChannel(shadow, false);
        await tick();
        expect(find.byType(Badge), findsNothing);
        scan.versions[Item.shadow] = scan.localOffer(shadow, true)!.version;
        await lib.rememberChannel(shadow, true);
        await tick();
        expect(find.byType(Badge), findsNothing);
      } finally {
        await t.pumpWidget(const SizedBox.shrink());
        lib.dispose();
      }
    },
  );
  test(
    'A quiet scan shares requests, honors 429, and never queries uninstalled or private targets',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final data = File('assets/games-v1.json').readAsStringSync();
      final extra = File('assets/extra-v1.json').readAsStringSync();
      final seen = <http.BaseRequest>[];
      final mainUri = GameCatalog.endpoint;
      final extraUri = mainUri.resolve('extra-v1.json');
      final client = MockClient.streaming((r, _) async {
        seen.add(r);
        if (r.url == mainUri) {
          return http.StreamedResponse(
            Stream.value(utf8.encode(data)),
            200,
            headers: {'etag': '"game"'},
          );
        }
        if (r.url == extraUri) {
          return http.StreamedResponse(
            Stream.value(const <int>[]),
            429,
            headers: {'retry-after': '3600'},
          );
        }
        throw StateError('Unexpected network request');
      });
      final mainFeed = GameCatalog(prefs, client, data);
      final second = GameCatalog.extra(prefs, client, extra);
      final lib = Library(
        preferences: prefs,
        github: GitHub(client: client),
        device: TestWindowsDevice(),
        gameCatalog: mainFeed,
        extraGames: second,
      );
      addTearDown(lib.dispose);
      lib.projects =
          (jsonDecode(File('assets/catalog.json').readAsStringSync()) as List)
              .cast<Map<String, dynamic>>()
              .map(Project.fromJson)
              .map((p) => p.windowsReleaseProject)
              .toList();
      final games = TestWindowsGames(lib)..versions.clear();
      final source = WindowsUpdates(lib, manager: games, idle: (_) => true);
      addTearDown(source.dispose);
      Future<List<UpdateItem>> scan() =>
          source.scan(refresh: true, automatic: () => true);
      expect(await scan(), isEmpty);
      expect(seen, isEmpty);
      games.versions.addAll({
        Item.shadow: '0.5.1',
        Item.glowferry: '0.1.0',
        Item.elemental: '0.31.0',
      });
      for (final p in lib.projects.where(
        (p) => {'shadow-strike-arena', 'glowferry', 'elemental'}.contains(p.id),
      )) {
        await lib.rememberChannel(p, true);
      }
      final fresh = await scan();
      expect(
        fresh.map((item) => item.id),
        unorderedEquals(['elemental', 'shadow-strike-arena']),
      );
      expect(seen.map((r) => r.url), unorderedEquals([mainUri, extraUri]));
      expect(second.stale, isTrue);
      expect(await scan(), hasLength(2));
      await second.refresh(force: true);
      expect(seen, hasLength(2));
      expect(seen.every((r) => r.headers['Authorization'] == null), isTrue);
      expect(games.calls, isEmpty);
    },
  );
}
