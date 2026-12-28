import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:core_app/data/game_catalog.dart';
import 'package:core_app/data/github.dart';
import 'package:core_app/data/library.dart';
import 'package:core_app/data/linux_game.dart';
import 'package:core_app/domain/game_feed.dart';
import 'package:core_app/domain/project.dart';
import 'package:core_app/platform/device.dart';
import 'package:core_app/platform/linux_store.dart';
import 'package:core_app/ui/linux_home.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

final seed = File('test/fixtures/games-revision-1.json').readAsStringSync();
final projects =
    (jsonDecode(File('assets/catalog.json').readAsStringSync()) as List)
        .cast<Map<String, dynamic>>()
        .map(Project.fromJson)
        .toList();
final eos = projects.singleWhere((p) => p.id == 'elemental');
final fighter = projects.singleWhere((p) => p.id == 'shadow-strike-arena');

Map newer() {
  final d = jsonDecode(seed);
  final row = d['games'][0];
  d['revision'] = 2;
  row['version'] = '0.32.0';
  row['tag'] = 'elemental-0.32.0-dev.1';
  row['sha'] = 'a' * 40;
  row['assets'] = [
    {
      'name': 'Elemental-Crossing-v0.32-Linux.tar.gz',
      'id': 91,
      'size': 500,
      'digest': 'sha256:${'e' * 64}',
    },
  ];
  d['windows'] = [
    {
      'game': 'elemental',
      'version': '0.32.0',
      'tag': 'elemental-0.32.0-dev.1',
      'name': 'Elemental-Crossing-v0.32-Windows.zip',
      'size': 500,
      'id': 95,
      'digest': 'sha256:${'6' * 64}',
      'pack': 'sha256:${'a' * 64}',
    },
  ];
  d['games'].add({
    'id': 'game-cloud',
    'title': 'Cloud Game',
    'version': '1.0.0',
    'tag': 'game-cloud-1.0.0',
    'sha': 'c' * 40,
    'assets': [
      {
        'name': 'game-cloud-1.0.0-Linux-x86_64.tar.gz',
        'id': 92,
        'size': 800,
        'digest': 'sha256:${'b' * 64}',
      },
    ],
  });
  return d;
}

class Local extends LinuxStore {
  Local() : super(dataHome: Directory.systemTemp.path);
  @override
  Future<Map<String, dynamic>?> localEntry(String id) async => id == 'elemental'
      ? {
          'dev': true,
          'version': '0.31.0',
          'digest': GameFeed.parse(seed).entries[id]!.archive['digest'],
        }
      : null;
  @override
  Future<bool> running(String id) async => false;
}

void main() {
  test(
    'A client can skip releases on Linux and Windows and still reject downgrade',
    () {
      final jump = jsonEncode(newer()).replaceAll('0.32', '0.39');
      final first = GameFeed.parse(seed);
      final later = GameFeed.parse(jump, previous: first);
      expect(later.entries['elemental']!.version, '0.39.0');
      expect(later.windows.single.version, '0.39.0');
      expect(
        () => GameFeed.parse(seed, previous: later),
        throwsFormatException,
      );
      expect(compareAvailableVersion('1.2.3', '1.2.99'), 1);
      expect(compareAvailableVersion('1.2.99', '1.2.3'), -1);
    },
  );

  late SharedPreferences prefs;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });
  test('only exact public versioned release files and monotonic updates', () {
    final first = GameFeed.parse(seed),
        fresh = GameFeed.parse(jsonEncode(newer()), previous: first);
    expect(
      fresh.entries['game-cloud']!.newProject.linuxX64!['executable'],
      'game-cloud-Linux/game-cloud.x86_64',
    );
    expect(fresh.entries['elemental']!.supports(eos), true);
    expect(fresh.entries['shadow-strike-arena']!.supports(fighter), true);
    for (final game in fresh.entries.values) {
      for (final p in projects.where((p) => p.id != game.id)) {
        expect(game.supports(p), false);
      }
    }
    for (final mutate in <void Function(Map)>[
      (m) => m['revision'] = 1,
      (m) => m['channel'] = 'stable',
      (m) => m['schema'] = 2,
      (m) => m['windows'][0]['url'] = 'https://example.org',
      (m) => m['windows'][0]['id'] = 91,
      (m) => m['windows'][0]['tag'] = 'main',
      (m) => m['windows'][0]['name'] = '../run.exe',
      (m) => m['windows'][0]['version'] = '0.33.0',
      (m) => m['windows'][0]['pack'] = '...',
      (m) => m['windows'][0]['size'] = 1 << 30,
      (m) => m['games'].removeAt(1),
      (m) => m['games'].add(m['games'].first),
      (m) => m['games'][2]['id'] = 'riverfold',
      (m) => m['games'][2]['title'] = 'Other\nExec=x',
      (m) => m['games'][0]['url'] = 'https://example.org',
      (m) => m['games'][0]['repository'] = 'elsewhere',
      (m) => m['games'][0]['tag'] = 'main',
      (m) => m['games'][0]['sha'] = 'a' * 7,
      (m) => m['games'][0]['assets'][0]['id'] = 92,
      (m) => m['games'][0]['assets'][0]['size'] = 1 << 30,
      (m) => m['games'][0]['assets'][0]['name'] = '../run.sh',
      (m) => m['games'][0]['assets'][0]['digest'] = 'no',
      (m) => m['games'][0]['assets'][0]['browser_download_url'] =
          'https://example.org',
      (m) => m['games'][1]['sha'] = 'b' * 40,
    ]) {
      final m = newer();
      mutate(m);
      expect(
        () => GameFeed.parse(jsonEncode(m), previous: first),
        throwsA(anything),
      );
    }
    final removed = newer()
      ..remove('windows')
      ..['revision'] = 3;
    expect(
      () => GameFeed.parse(jsonEncode(removed), previous: fresh),
      throwsFormatException,
    );
    expect(
      fresh.windows.single.url.toString(),
      'https://github.com/khonager/core/releases/download/elemental-0.32.0-dev.1/Elemental-Crossing-v0.32-Windows.zip',
    );
    final lower = jsonDecode(seed)..['revision'] = 3;
    lower['games'].add(newer()['games'].last);
    expect(
      () => GameFeed.parse(jsonEncode(lower), previous: fresh),
      throwsFormatException,
    );
  });
  test(
    'one anonymous conditional request, cached restart, bad responses and offline Play',
    () async {
      final responses = <Object>[
        jsonEncode(newer()),
        304,
        '{',
        'x' * (gameFeedLimit + 1),
        seed,
        302,
        429,
        503,
        SocketException('offline'),
      ];
      var calls = 0;
      final client = MockClient((r) async {
        expect(r.url, GameCatalog.endpoint);
        expect(r.headers['Authorization'], isNull);
        expect(r.followRedirects, false);
        if (calls > 0) expect(r.headers['If-None-Match'], '"v2"');
        calls++;
        final item = responses.removeAt(0);
        if (item is Exception) throw item;
        if (item is int) return http.Response('', item);
        return http.Response(item as String, 200, headers: {'etag': '"v2"'});
      });
      final a = GameCatalog(prefs, client, seed);
      await Future.wait([a.refresh(), a.refresh(force: true)]);
      expect(a.current.revision, 2);
      expect(calls, 1);
      await a.refresh(force: true);
      expect(a.stale, false);
      a.dispose();
      final b = GameCatalog(prefs, client, seed);
      final lib = Library(
        preferences: prefs,
        github: GitHub(client: client)..token = 'private-test',
        device: Device(),
        gameCatalog: b,
      );
      addTearDown(lib.dispose);
      final g = LinuxGame(lib, eos, store: Local());
      addTearDown(g.dispose);
      await g.refresh(force: false);
      expect(calls, 2);
      expect(g.offer!.version, '0.32.0');
      while (responses.isNotEmpty) {
        await g.refresh();
        expect(b.stale, true);
        expect(g.cachedCatalog, true);
        expect(b.current.revision, 2);
        expect(g.offer!.version, '0.32.0');
        expect(g.installed!['version'], '0.31.0');
        expect(g.locked, false);
      }
      await g.select(false);
      expect(g.offer, isNull);
      await g.select(true);
      expect(g.canInstall, true);
      final other = LinuxGame(lib, fighter, store: Local());
      addTearDown(other.dispose);
      await other.refreshLocal();
      expect(other.dev, false);
      expect(other.offer, isNull);
      await other.select(true);
      expect(other.offer!.publicDownload!.host, 'github.com');
      expect(other.offer!.runnerDigest, isNotNull);
      expect(other.offer!.deltaDigest, isNotNull);
    },
  );
  test(
    'a corrupt cache cannot introduce titles or hide the bootstrap',
    () async {
      await prefs.setString(
        'games.public.linux.v1',
        jsonEncode({
          'data': jsonEncode(newer()),
          'checksum': 'x',
          'etag': 'fake',
        }),
      );
      final c = MockClient((_) async => http.Response('not a feed', 200));
      final catalog = GameCatalog(prefs, c, seed);
      expect(catalog.current.revision, 1);
      await catalog.refresh();
      expect(catalog.stale, true);
      expect(catalog.current.entries.keys, [
        'elemental',
        'shadow-strike-arena',
      ]);
      catalog.dispose();
      c.close();
    },
  );

  if (!LinuxStore.supported) return;
  testWidgets(
    'Deck refresh adds a new title and update without replacing the running Core UI',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      var requests = 0;
      final response = Completer<http.Response>();
      final client = MockClient((r) async {
        expect(r.url, GameCatalog.endpoint);
        requests++;
        return response.future;
      });
      final catalog = GameCatalog(prefs, client, seed);
      final lib = Library(
        preferences: prefs,
        github: GitHub(client: client),
        device: Device(),
        gameCatalog: catalog,
      )..projects = projects;
      addTearDown(lib.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: GameLibrary(
            library: lib,
            projects: [eos],
            store: Local(),
            offline: Directory('no-offline-build'),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(find.text('Play'), findsOneWidget);
      expect(find.text('Cloud Game'), findsNothing);
      expect(requests, 1);
      await tester.ensureVisible(find.text('Search library'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Search library'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Cloud');
      await tester.pumpAndSettle();
      expect(find.text('Cloud Game'), findsNothing);
      response.complete(http.Response(jsonEncode(newer()), 200));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();
      expect(catalog.current.revision, 2);
      expect(find.text('Cloud Game'), findsOneWidget);
      await tester.tap(find.byTooltip('Back to library'));
      await tester.pumpAndSettle();
      expect(requests, 1);
      expect(find.textContaining('Update to 0.32.0'), findsOneWidget);
      expect(find.text('Play'), findsOneWidget);
      await tester.tap(find.text('Cloud Game'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('View development build'));
      await tester.pumpAndSettle();
      expect(find.text('Install'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );
}
