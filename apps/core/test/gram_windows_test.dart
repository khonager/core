import 'dart:convert';
import 'dart:io';

import 'package:core_app/data/game_catalog.dart';
import 'package:core_app/data/github.dart';
import 'package:core_app/data/library.dart';
import 'package:core_app/data/update_queue.dart';
import 'package:core_app/data/windows_updates.dart';
import 'package:core_app/domain/game_feed.dart';
import 'package:core_app/domain/project.dart';
import 'package:core_app/platform/catalog_link.dart' show Item;
import 'package:core_app/ui/windows_install.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/windows_update_fakes.dart';

void main() {
  final raw = File('assets/gram-v1.json').readAsStringSync();
  test('Gram feed is isolated, immutable and binds both native builds', () {
    final seed = GameFeed.parse(raw, gram: true);
    expect(seed.entries.keys, ['gram']);
    expect(seed.windows.single.game, 'gram');
    expect(() => GameFeed.parse(raw), throwsA(anything));
    expect(() => GameFeed.parse(raw, extra: true), throwsA(anything));
    for (final change in <void Function(Map)>[
      (m) => m['games'][0]['id'] = 'gram-witness',
      (m) => m['channel'] = 'stable',
      (m) => m['windows'][0]['name'] = '../Gram.exe',
      (m) => m['windows'][0]['id'] = m['games'][0]['assets'][0]['id'],
      (m) => m['games'][0]['assets'][0]['url'] = 'https://example.org',
      (m) => m['games'][0]['assets'][0]['size'] = 0,
      (m) => m['games'][0]['assets'][0]['digest'] = 'sha256:${'0' * 64}',
      (m) => m['games'][0]['tag'] = 'native-v0.1.1',
      (m) => m['windows'][0]['version'] = '0.1.1',
      (m) => m['windows'][0]['pack'] = 'sha256:${'a' * 64}',
      (m) => m.remove('windows'),
      (m) => m['revision'] = 0,
    ]) {
      final m = jsonDecode(raw) as Map;
      change(m);
      expect(
        () => GameFeed.parse(jsonEncode(m), previous: seed, gram: true),
        throwsA(anything),
      );
    }
  });

  testWidgets(
    'Installed Gram 0.1.1 offers one anonymous Development update, honors Stable, and never downgrades',
    (t) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final requests = <http.BaseRequest>[];
      final client = MockClient.streaming((r, _) async {
        requests.add(r);
        return http.StreamedResponse(
          const Stream.empty(),
          429,
          headers: {'retry-after': '3600'},
        );
      });
      final feed = GameCatalog.gram(prefs, client, raw);
      final lib = Library(
        preferences: prefs,
        device: TestWindowsDevice(),
        github: GitHub(client: client),
        gramGames: feed,
      );
      addTearDown(lib.dispose);
      final project =
          (jsonDecode(File('assets/catalog.json').readAsStringSync()) as List)
              .cast<Map<String, dynamic>>()
              .map(Project.fromJson)
              .singleWhere((p) => p.id == 'gram')
              .windowsReleaseProject;
      lib.projects = [project];
      final manager = TestWindowsGames(lib)..versions.clear();
      final source = WindowsUpdates(lib, manager: manager, idle: (_) => true);
      final queue = UpdateQueue(source, (_, _, _) async => false);
      lib.updates = queue;
      Future<List<UpdateItem>> quiet() =>
          source.scan(refresh: true, automatic: () => true);
      expect(await t.runAsync(quiet), isEmpty);
      expect(requests, isEmpty);
      // Simulate only the result of a pinned legacy installation check and
      // the installer. Use the real resolver, queue and release binding.
      manager.versions[Item.gram] = '0.1.1';
      expect(await t.runAsync(quiet), isEmpty);
      expect(feed.stale, isTrue);
      expect(await t.runAsync(quiet), isEmpty);
      await t.runAsync(() => queue.scan());
      expect(requests, hasLength(1));
      expect(requests.single.url, GameCatalog.endpoint.resolve('gram-v1.json'));
      expect(requests.single.headers['Authorization'], isNull);
      expect(queue.warning, contains('Reconnect'));
      final job = queue.rows.single;
      final offer = manager.localOffer(project, true)!;
      expect(offer.publicDownload, feed.current.windows.last.url);
      expect(job.item.installed, '0.1.1');
      expect(job.item.version, '0.1.2');
      expect(job.item.development, isTrue);
      await lib.rememberChannel(project, false);
      await queue.start(job);
      expect(job.stage, UpdateStage.failed);
      expect(manager.calls, isEmpty);
      await queue.scan(refresh: false);
      expect(queue.rows, isEmpty);
      await lib.rememberChannel(project, true);
      await queue.scan(refresh: false);
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: WindowsInstall(
              library: lib,
              manager: manager,
              project: project,
              dev: lib.prefersDevelopment(project),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.textContaining('Installed 0.1.1'), findsOneWidget);
      expect(find.text('Launch'), findsOneWidget);
      await t.tap(find.text('Update for Windows'));
      await t.pumpAndSettle();
      expect(find.textContaining('Installed 0.1.2'), findsOneWidget);
      expect(find.text('Launch'), findsOneWidget);
      expect(find.text('Update for Windows'), findsNothing);
      await t.pumpWidget(const SizedBox.shrink());
      expect(manager.calls, ['gram']);
      expect(manager.versions[Item.gram], '0.1.2');
      await queue.scan(refresh: false);
      expect(queue.rows, isEmpty);
      manager.versions[Item.gram] = '0.1.3';
      await queue.scan(refresh: false);
      expect(queue.rows, isEmpty);
      expect(requests, hasLength(1));
    },
  );
}
