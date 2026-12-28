import 'dart:convert';
import 'dart:io' show Directory, File, FileMode;
import 'package:core_app/data/game_catalog.dart';
import 'package:core_app/data/github.dart';
import 'package:core_app/data/library.dart';
import 'package:core_app/data/windows_games.dart';
import 'package:core_app/domain/game_feed.dart';
import 'package:core_app/domain/project.dart';
import 'package:core_app/platform/catalog_link.dart' show Item;
import 'package:core_app/platform/device.dart';
import 'package:core_app/ui/windows_install.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _PC extends Device {
  @override
  bool get windows => true;
  @override
  bool get windowsX64 => true;
  @override
  bool get android => false;
  @override
  bool get linux => false;
}

class _RefreshDuringInspection extends WindowsGames {
  _RefreshDuringInspection(super.library, Directory profile, this.feed)
    : super(profile: profile);
  final GameFeed feed;
  @override
  Future<String?> installed(Item item) async {
    final current = await super.installed(item);
    library.gameCatalog!.current = feed;
    return current;
  }
}

void main() {
  late Directory profile;
  late Library library;
  late Project project;
  late GameCatalog catalog;
  late GameFeed next;
  late List<Uri> requested;
  late WindowsGames games;
  setUp(() async {
    profile = await Directory.systemTemp.createTemp('local-managed-win-');
    addTearDown(() => profile.delete(recursive: true));
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    requested = [];
    final httpClient = MockClient((req) async {
      requested.add(req.url);
      return http.Response('', 503);
    });
    final seed = File('test/fixtures/games-revision-1.json').readAsStringSync();
    catalog = GameCatalog(prefs, httpClient, seed);
    final row = jsonDecode(seed);
    row['revision']++;
    final eos = (row['games'] as List).singleWhere(
      (r) => r['id'] == 'elemental',
    );
    eos['version'] = '0.32.0';
    eos['tag'] = 'elemental-0.32.0-dev.1';
    eos['assets'] = [
      {
        'id': 909,
        'size': 123,
        'name': 'Elemental-Crossing-v0.32-Linux.tar.gz',
        'digest': 'sha256:${'a' * 64}',
      },
    ];
    row['windows'] = [
      {
        'game': 'elemental',
        'tag': eos['tag'],
        'version': '0.32.0',
        'id': 910,
        'size': 234,
        'name': 'Elemental-Crossing-v0.32-Windows.zip',
        'pack': 'sha256:${'b' * 64}',
        'digest': 'sha256:${'c' * 64}',
      },
    ];
    next = GameFeed.parse(jsonEncode(row), previous: catalog.current);
    library = Library(
      preferences: prefs,
      github: GitHub(client: httpClient),
      device: _PC(),
      gameCatalog: catalog,
    );
    addTearDown(library.dispose);
    project = Project.fromJson(
      (jsonDecode(File('assets/catalog.json').readAsStringSync()) as List)
          .singleWhere((r) => r['id'] == 'elemental'),
    );
    library.projects = [project];
    await library.rememberChannel(project, true);
    games = WindowsGames(library, profile: profile);
    addTearDown(games.dispose);
  });

  testWidgets(
    'Windows refuses a release that replaced the displayed offer before tap',
    (t) async {
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: WindowsInstall(
              project: project,
              library: library,
              dev: true,
              manager: games,
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.textContaining('0.31.0'), findsOneWidget);
      // An async refresh completed, but the next frame has not rendered.
      catalog.current = next;
      Future<void> pressInstall() async {
        await t.runAsync(() async {
          await t.tap(find.text('Install for Windows'));
          for (var n = 0; games.busy && n < 150; n++) {
            await Future<void>.delayed(const Duration(milliseconds: 10));
          }
        });
        await t.pumpAndSettle();
      }

      await pressInstall();
      expect(requested, isEmpty);
      expect(find.text('Check again'), findsOneWidget);
      await t.tap(find.text('Check again'));
      await t.pumpAndSettle();
      expect(find.textContaining('0.32.0'), findsOneWidget);
      await pressInstall();
      expect(
        requested.single.path,
        endsWith('Elemental-Crossing-v0.32-Windows.zip'),
      );
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  test(
    'Windows revalidates the selection after local disk inspection',
    () async {
      final service = _RefreshDuringInspection(library, profile, next);
      addTearDown(service.dispose);
      await expectLater(service.installLocal(project), throwsStateError);
      expect(requested, isEmpty);
    },
  );

  test(
    'a reduced catalog cannot reoffer a lower build over a newer managed directory',
    () async {
      final base = Directory(
        '${profile.path}/CoreManagedGames/elemental-0.32.0',
      );
      await base.create(recursive: true);
      // An unknown name must never authorize a launch or be treated as absent.
      final marker = File('${base.path}/readme.txt')..writeAsStringSync('keep');
      final save = File('${profile.path}/save.dat')..writeAsStringSync('keep');
      final handle = await marker.open(mode: FileMode.read);
      try {
        await expectLater(
          games.installLocal(project),
          throwsA(isA<WindowsCatalogBehind>()),
        );
        expect(requested, isEmpty);
        await expectLater(
          games.installed(Item.elemental),
          throwsA(isA<WindowsCatalogBehind>()),
        );
        expect(marker.readAsStringSync(), 'keep');
        expect(save.readAsStringSync(), 'keep');
        expect(await handle.length(), 4);
      } finally {
        await handle.close();
      }
    },
  );

  test(
    'unrelated directories and an older backup do not block a normal offer',
    () async {
      for (final name in [
        'elemental-0.30.0',
        'ShadowStrikeArena-8.0.0',
        'elemental-notes',
        'elemental-0.33.0-backup',
      ]) {
        await Directory(
          '${profile.path}/CoreManagedGames/$name',
        ).create(recursive: true);
      }
      await games.installLocal(project);
      expect(
        requested.single.path,
        endsWith('Elemental-Crossing-v0.31-Windows.zip'),
      );
    },
  );
}
