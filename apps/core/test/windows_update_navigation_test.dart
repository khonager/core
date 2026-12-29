import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:core_app/ui/windows_install.dart';
import 'package:core_app/main.dart' show CoreApp;
import 'package:material_ui/material_ui.dart';

import 'package:core_app/data/game_catalog.dart';
import 'package:core_app/data/github.dart';
import 'package:core_app/data/library.dart';
import 'package:core_app/data/update_queue.dart';
import 'package:core_app/data/windows_updates.dart';
import 'package:core_app/domain/project.dart';
import 'package:core_app/platform/catalog_link.dart' show Item;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/windows_update_fakes.dart';

// The native update suite needs an unmodified HttpClient for verified releases.
// Register Flutter widget bindings only in this separate test isolate.
void main() {
  for (final detailsFirst in [false, true]) {
    testWidgets(
      'Shared Windows update survives navigation (details first $detailsFirst)',
      (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = const Size(1280, 800);
        addTearDown(t.view.resetDevicePixelRatio);
        addTearDown(t.view.resetPhysicalSize);
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final client = MockClient(
          (_) async => throw http.ClientException('Offline'),
        );
        final library = Library(
          preferences: prefs,
          github: GitHub(client: client),
          device: TestWindowsDevice(),
          gameCatalog: GameCatalog(
            prefs,
            client,
            File('assets/games-v1.json').readAsStringSync(),
          ),
        );
        addTearDown(library.dispose);
        library.projects =
            (jsonDecode(File('assets/catalog.json').readAsStringSync()) as List)
                .cast<Map<String, dynamic>>()
                .map(Project.fromJson)
                .map((p) => p.windowsReleaseProject)
                .toList();
        final games = TestWindowsGames(library);
        final queue = UpdateQueue(
          WindowsUpdates(library, manager: games, idle: (exe) => true),
          (title, message, action) async => false,
        );
        addTearDown(queue.dispose);
        final project = library.projects.singleWhere(
          (p) => p.id == 'odd-shift',
        );
        library.projects = [project];
        library.states[project.id] = ProjectState();
        games.blocked = Completer<void>();
        library.updates = queue;
        addTearDown(() {
          library.updates = null;
        });
        if (detailsFirst) {
          await t.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: WindowsInstall(
                  library: library,
                  project: project,
                  manager: games,
                  dev: false,
                ),
              ),
            ),
          );
          await t.pumpAndSettle();
          await t.tap(find.text('Update for Windows'));
          await t.pumpAndSettle();
          expect(games.calls, ['odd-shift']);
        }
        await t.pumpWidget(CoreApp(library: library));
        await t.pumpAndSettle();
        await t.tap(find.text('Updates'));
        await t.pumpAndSettle();
        if (!detailsFirst) {
          await t.tap(find.text('Update'));
          await t.pumpAndSettle();
        }
        final running = queue.current;
        expect(running, isNotNull);
        expect(find.textContaining('25%'), findsOneWidget);
        await t.tap(find.text('Library'));
        await t.pumpAndSettle();
        await t.tap(find.text(project.name).first);
        await t.pumpAndSettle();
        expect(queue.current, same(running));
        expect(find.textContaining('25%'), findsOneWidget);
        expect(find.text('Update for Windows'), findsNothing);
        await t.tap(find.text('Cancel'));
        await t.pumpAndSettle();
        expect(games.stop, isTrue);
        expect(games.calls, ['odd-shift']);
        expect(games.versions[Item.odd], '1.5.0');
        expect(queue.rows.single.stage, UpdateStage.cancelled);
      },
    );
  }
}
