import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:core_app/data/game_catalog.dart';
import 'package:core_app/data/github.dart';
import 'package:core_app/data/library.dart';
import 'package:core_app/data/windows_snapshot.dart';
import 'package:core_app/domain/project.dart';
import 'package:core_app/platform/catalog_link.dart' show Item;
import 'package:core_app/ui/windows_install.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'fixtures/windows_update_fakes.dart';

class Probe extends TestWindowsGames {
  Probe(super.library);
  int checks = 0;
  int removals = 0;
  @override
  bool get supportsManagedRemoval => true;
  @override
  Future<void> uninstallManaged(Item item, String expected) async {
    expect(versions[item], expected);
    removals++;
    versions.remove(item);
  }

  @override
  Future<String?> installed(Item item) async {
    checks++;
    return versions[item];
  }
}

void main() {
  testWidgets(
    'WindowsInstall A B A warm first frame, offline and channel invalidation',
    (t) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      var requests = 0;
      final client = MockClient((_) async {
        requests++;
        throw http.ClientException('offline');
      });
      final catalog = GameCatalog(
        prefs,
        client,
        File('assets/games-v1.json').readAsStringSync(),
      );
      final lib = Library(
        preferences: prefs,
        github: GitHub(client: client),
        device: TestWindowsDevice(),
        gameCatalog: catalog,
      );
      addTearDown(lib.dispose);
      final games = Probe(lib);
      addTearDown(games.dispose);
      final projects =
          (jsonDecode(File('assets/catalog.json').readAsStringSync()) as List)
              .cast<Map<String, dynamic>>()
              .map(Project.fromJson);
      final a = projects.singleWhere((p) => p.id == 'odd-shift');
      final b = projects.singleWhere((p) => p.id == 'elemental');
      Future<void> show(Project p) async {
        unawaited(catalog.refreshQuietly());
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: WindowsInstall(
                key: ValueKey(p.id),
                project: p,
                library: lib,
                dev: false,
                manager: games,
              ),
            ),
          ),
        );
      }

      await show(a);
      await t.pumpAndSettle();
      await show(b);
      await t.pumpAndSettle();
      final start = t.binding.clock.now();
      await show(a);
      expect(find.textContaining('Installed 1.5.0'), findsOneWidget);
      expect(games.checks, 2);
      expect(requests, 1);
      debugPrint(
        'A B A first warm frame: ${t.binding.clock.now().difference(start).inMilliseconds} simulated ms, ${games.checks} local inspections, $requests offline request',
      );
      for (var i = 0; i < 6; i++) {
        await show(b);
        await show(a);
        expect(find.textContaining('Installed 1.5.0'), findsOneWidget);
      }
      expect(games.checks, 2);
      expect(requests, 1);
      await lib.rememberChannel(a, true);
      games.versions[Item.odd] = '1.6.0';
      await show(a);
      await t.pumpAndSettle();
      expect(games.checks, 3);
      expect(find.textContaining('Installed 1.6.0'), findsOneWidget);
      await t.tap(find.text('Keep one previous version after updates'));
      await t.pumpAndSettle();
      expect(games.keepPrevious(Item.odd), isTrue);
      await t.tap(find.text('Uninstall'));
      await t.pumpAndSettle();
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(games.removals, 0);
      await t.tap(find.text('Uninstall'));
      await t.pumpAndSettle();
      await t.tap(find.text('Uninstall').last);
      await t.pumpAndSettle();
      expect(games.removals, 1);
      expect(find.textContaining('Installed 1.6.0'), findsNothing);
    },
  );
  test(
    'late result cannot overwrite replacement or duplicate a read',
    () async {
      final scope = Object();
      final old = WindowsSnapshot.forProject(scope, 'a');
      final latch = Completer<String?>();
      final read = old.inspect(() => latch.future);
      expect(old.inspect(() => throw StateError('duplicate')), same(read));
      WindowsSnapshot.clear(scope);
      final next = WindowsSnapshot.forProject(scope, 'a');
      await next.inspect(() async => 'new');
      latch.complete('old');
      await read;
      expect(WindowsSnapshot.forProject(scope, 'a').version, 'new');
    },
  );
}
