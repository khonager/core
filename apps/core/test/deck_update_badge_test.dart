import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:core_app/data/core_updater.dart';
import 'package:core_app/data/deck_update_badge.dart';
import 'package:core_app/data/deck_updates.dart';
import 'package:core_app/data/game_catalog.dart';
import 'package:core_app/data/github.dart';
import 'package:core_app/data/library.dart';
import 'package:core_app/data/linux_download.dart';
import 'package:core_app/data/linux_game.dart';
import 'package:core_app/data/update_queue.dart';
import 'package:core_app/domain/project.dart';
import 'package:core_app/platform/device.dart';
import 'package:core_app/platform/linux_self_update.dart';
import 'package:core_app/platform/linux_store.dart';
import 'package:core_app/ui/linux_home.dart';
import 'package:core_app/ui/updates_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _projects =
    (jsonDecode(File('assets/catalog.json').readAsStringSync()) as List)
        .cast<Map<String, dynamic>>()
        .map(Project.fromJson);
final _eos = _projects.singleWhere((p) => p.id == 'elemental');
final _arena = _projects.singleWhere((p) => p.id == 'shadow-strike-arena');
final _feed = File('assets/games-v1.json').readAsStringSync();
final _linux = TargetPlatformVariant.only(TargetPlatform.linux);

class _Store extends LinuxStore {
  final versions = <String, String>{};
  @override
  Future<Map<String, dynamic>?> localEntry(String id) async {
    final version = versions[id];
    return version == null
        ? null
        : {'version': version, 'dev': true, 'digest': 'sha256:${'a' * 64}'};
  }

  @override
  Future<bool> running(String id) async => false;
}

class _Installer extends LinuxSelfUpdate {
  @override
  Future<String?> currentVersion() async => '0.1.0-dev.54';
}

class _Core extends CoreUpdater {
  _Core() : super(cache: Directory.systemTemp, installer: _Installer());
  @override
  Future<void> start() async {}
  void stage(bool staged) {
    pending = staged;
    current = 'a' * 40;
    offer = LinuxBuild(
      version: '0.1.0-dev.55',
      dev: true,
      digest: 'sha256:${'b' * 64}',
      size: 50,
      sha: 'b' * 40,
    );
    notifyListeners();
  }
}

// Widget time advances independently of DateTime.now inside GameCatalog.
// Expire only its inner TTL, leaving real parsing, ETags and coalescing intact.
class _Elapsed extends GameCatalog {
  _Elapsed(SharedPreferences prefs, http.Client client)
    : super(prefs, client, _feed);
  final forced = <bool>[];
  @override
  Future<void> refresh({bool force = false}) {
    forced.add(force);
    return super.refresh(force: true);
  }
}

void main() {
  if (!LinuxStore.supported) return;
  late _Store store;
  late _Core core;
  late SharedPreferences prefs;
  Future<void> prepare() async {
    SharedPreferences.setMockInitialValues({
      'release.development.shadow-strike-arena': true,
    });
    prefs = await SharedPreferences.getInstance();
    store = _Store();
    core = _Core();
  }

  Library library(http.Client client, GameCatalog feed) {
    final lib = Library(
      preferences: prefs,
      device: Device(),
      github: GitHub(client: client),
      gameCatalog: feed,
    )..projects = [_eos, _arena];
    addTearDown(lib.dispose);
    return lib;
  }

  Future<void> flush(WidgetTester t) async {
    await t.runAsync(() => Future<void>.delayed(Duration.zero));
    await t.pumpAndSettle();
  }

  testWidgets(
    'Deck badge uses the actual Updates route and selected installed channel',
    (t) async {
      await prepare();
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(1280, 800);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final requests = <Uri>[];
      final client = MockClient((r) async {
        requests.add(r.url);
        if (r.url == GameCatalog.endpoint) return http.Response(_feed, 200);
        return http.Response('{}', 404);
      });
      final lib = library(client, GameCatalog(prefs, client, _feed));
      store.versions[_arena.id] = '0.5.2';
      await t.pumpWidget(
        MaterialApp(
          home: GameLibrary(
            library: lib,
            projects: [_arena, _eos],
            store: store,
            updater: core,
          ),
        ),
      );
      await t.pumpAndSettle();
      await flush(t);
      final dot = find.byKey(const ValueKey('deck-update-badge'));
      expect(dot, findsOneWidget);
      await t.tap(find.text(_arena.name).first);
      await t.pumpAndSettle();
      await t.tap(find.text('Stable'));
      await t.pumpAndSettle();
      expect(lib.prefersDevelopment(_arena), isFalse);
      expect(dot, findsNothing);
      await t.tap(find.text('Development'));
      await t.pumpAndSettle();
      expect(dot, findsOneWidget);
      await t.tap(find.text('Updates'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 250));
      await flush(t);
      final queue = t.widget<UpdatesScreen>(find.byType(UpdatesScreen)).shared!;
      expect(queue.rows.map((r) => r.item.id), [_arena.id]);
      expect(queue.busy, isFalse);
      final count = requests.length;
      await t.pump(const Duration(minutes: 30));
      expect(requests, hasLength(count));
      await t.pageBack();
      await t.pumpAndSettle();
      expect(dot, findsOneWidget);
      expect(requests.every((u) => u == GameCatalog.endpoint), isTrue);
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: _linux,
  );

  testWidgets(
    'Installed feeds share one conditional GET, pause, back off and preserve queue ownership',
    (t) async {
      await prepare();
      var now = DateTime.utc(2026, 1, 1);
      Future<void> elapse(int minutes) async {
        now = now.add(Duration(minutes: minutes));
        await t.pump(Duration(minutes: minutes));
        await flush(t);
      }

      final seen = <http.Request>[];
      final response = Completer<http.Response>();
      final client = MockClient((r) async {
        seen.add(r);
        return switch (seen.length) {
          1 => http.Response(_feed, 200, headers: {'etag': '"revision"'}),
          2 => response.future,
          3 => http.Response('{}', 429),
          _ => http.Response('', 304),
        };
      });
      final catalog = _Elapsed(prefs, client);
      final lib = library(client, catalog);
      final games = [
        for (final p in lib.projects) LinuxGame(lib, p, store: store),
      ];
      final source = DeckUpdates(games, core);
      final queue = UpdateQueue(
        source,
        (_, _, _) => throw StateError('unexpected review'),
      );
      final badge = DeckUpdateBadge(source, queue, now: () => now)
        ..visible = true;
      try {
        for (final game in games) {
          await game.refreshLocal();
        }
        await elapse(45);
        expect(badge.value, isFalse);
        expect(seen, isEmpty);
        store.versions.addAll({_eos.id: '0.37.0', _arena.id: '0.5.2'});
        for (final game in games) {
          await game.refreshLocal();
        }
        expect(badge.value, isTrue);
        await elapse(14);
        expect(seen, isEmpty);
        await elapse(1);
        expect(seen, hasLength(1));
        await elapse(15);
        expect(seen, hasLength(2));
        expect(seen.last.headers['if-none-match'], '"revision"');
        final overlap = catalog.refresh();
        expect(seen, hasLength(2));
        await games[0].select(false);
        await games[1].select(false);
        response.complete(http.Response('', 304));
        await t.pump();
        await flush(t);
        await overlap;
        await t.pump();
        expect(badge.value, isFalse);
        await elapse(30);
        expect(seen, hasLength(2));
        badge.visible = false;
        await games.last.select(true);
        await elapse(45);
        expect(seen, hasLength(2));
        badge.visible = true;
        await elapse(0);
        expect(seen, hasLength(3));
        expect(badge.value, isFalse);
        await elapse(29);
        expect(seen, hasLength(3));
        await elapse(1);
        expect(seen, hasLength(4));
        expect(badge.value, isTrue);
        final job = Completer<UpdateResult>();
        final running = queue.submit(
          UpdateItem(
            id: 'test',
            title: 'Existing job',
            version: '2.0.0',
            installed: '1.0.0',
            development: false,
            binding: 'one',
            apply: (_) => job.future,
          ),
        );
        await t.pump();
        final active = queue.active;
        expect(active, isNotNull);
        expect(badge.value, isFalse);
        await elapse(30);
        expect(seen, hasLength(4));
        expect(queue.active, same(active));
        store.versions.remove(_arena.id);
        job.complete(UpdateResult.installed);
        await running;
        await elapse(0);
        expect(seen, hasLength(4));
        expect(badge.value, isFalse);
        expect(
          seen.every(
            (r) =>
                r.url == GameCatalog.endpoint &&
                !r.headers.containsKey('authorization'),
          ),
          isTrue,
        );
        expect(catalog.forced.every((force) => !force), isTrue);
        core.stage(false);
        await t.pump();
        expect(badge.value, isTrue);
        core.stage(true);
        expect(badge.value, isFalse);
        expect(queue.rows.single, same(active));
      } finally {
        badge.dispose();
        queue.dispose();
        core.dispose();
        for (final game in games) {
          game.dispose();
        }
      }
    },
    variant: _linux,
  );
}
