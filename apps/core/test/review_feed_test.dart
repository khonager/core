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
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
// Test-only storage failure simulation.
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

final seed = File('test/fixtures/games-revision-1.json').readAsStringSync();
final baseline = GameFeed.parse(seed);
final projects =
    (jsonDecode(File('assets/catalog.json').readAsStringSync()) as List)
        .cast<Map<String, dynamic>>()
        .map(Project.fromJson)
        .toList();
final eos = projects.singleWhere((p) => p.id == 'elemental');
final fighter = projects.singleWhere((p) => p.id == 'shadow-strike-arena');
Map<String, dynamic> next(int step) {
  final data = jsonDecode(seed) as Map<String, dynamic>;
  data['revision'] += step;
  final row = data['games'].singleWhere((r) => r['id'] == 'elemental');
  row['version'] = '5.$step.0';
  row['tag'] = 'elemental-5.$step.0-dev.1';
  row['sha'] = 'c' * 40;
  row['assets'] = [
    {
      'name': 'Elemental-Crossing-v5.$step-Linux.tar.gz',
      'size': 320,
      'digest': 'sha256:${step.toString() * 64}',
      'id': 100 + step,
    },
  ];
  return data;
}

class Empty extends LinuxStore {
  Empty() : super(dataHome: Directory.systemTemp.path);
  @override
  Future<Map<String, dynamic>?> localEntry(String id) async => null;
  @override
  Future<bool> running(String id) async => false;
}

class RejectStore extends InMemorySharedPreferencesStore {
  RejectStore() : super.empty();
  @override
  Future<bool> setValue(String type, String key, Object value) async => false;
}

void main() {
  late SharedPreferences prefs;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });
  test(
    'anonymous fixed origin, wrong channels, unknown IDs, extra fields and malformed asset metadata never replace accepted feed',
    () async {
      var data = jsonEncode(next(1));
      final client = MockClient((r) async {
        expect(r.method, 'GET');
        expect(r.followRedirects, false);
        expect(
          r.url,
          Uri.parse(
            'https://raw.githubusercontent.com/khonager/core/refs/heads/catalog/development-v1/games.json',
          ),
        );
        expect(r.headers.containsKey('Authorization'), false);
        return http.Response(data, 200);
      });
      final feed = GameCatalog(prefs, client, seed);
      await feed.refresh();
      expect(feed.current.revision, baseline.revision + 1);
      final accepted = feed.current;
      for (final f in <void Function(Map)>[
        (d) => d['games'][0]['assets'][0]['size'] = 0,
        (d) => d['games'][0]['assets'][0]['size'] = 1.5,
        (d) => d['games'][0]['assets'][0]['size'] = (512 << 20) + 1,
        (d) => d['games'][0]['assets'][0]['id'] = 0,
        (d) => d['games'][0]['assets'][0]['name'] = 'other-linux.tar.gz',
        (d) =>
            d['games'][0]['assets'][0]['url'] = 'https://example.invalid/file',
        (d) => d['games'][0]['assets'][0]['digest'] = 'sha256:${'0' * 64}',
        (d) => d['games'][0]['assets'][0]['digest'] = 'sha256:${'f' * 63}',
        (d) => d['games'][0]['id'] = 'riverfold-currents',
        (d) => d['channel'] = 'stable',
        (d) => d['revision'] = baseline.revision,
        (d) => d['revision'] = baseline.revision + 1,
        (d) => d['games'][0]['repository'] = 'other/repo',
      ]) {
        final candidate = next(2);
        f(candidate);
        data = jsonEncode(candidate);
        await feed.refresh(force: true);
        expect(feed.stale, true);
        expect(feed.current, same(accepted));
        expect(
          GameCatalog(prefs, client, seed).current.revision,
          accepted.revision,
        );
      }
      expect(
        feed.current.entries.values.any(
          (r) => r.supports(
            projects.singleWhere((p) => p.id == 'riverfold-currents'),
          ),
        ),
        false,
      );
    },
  );
  test('asset object key ordering does not freeze unrelated valid updates', () {
    final d = next(1);
    final row = d['games'].singleWhere((r) => r['id'] == 'shadow-strike-arena');
    for (final file in row['assets'] as List) {
      final keys = file.keys.toList()..sort();
      final sorted = <String, dynamic>{
        for (final k in keys) k as String: file[k],
      };
      file
        ..clear()
        ..addAll(sorted);
    }
    expect(
      GameFeed.parse(jsonEncode(d), previous: baseline).revision,
      baseline.revision + 1,
    );
  });
  test(
    'failed preference commit does not promote a rejected feed on catalog recreation',
    () async {
      final client = MockClient(
        (r) async => http.Response(jsonEncode(next(1)), 200),
      );
      final cat = GameCatalog(prefs, client, seed);
      final old = SharedPreferencesStorePlatform.instance;
      SharedPreferencesStorePlatform.instance = RejectStore();
      addTearDown(() => SharedPreferencesStorePlatform.instance = old);
      await cat.refresh();
      expect(cat.stale, true);
      expect(cat.current.revision, baseline.revision);
      expect(
        GameCatalog(prefs, client, seed).current.revision,
        baseline.revision,
      );
    },
  );
  test('304 retains last good cache and check time across restart', () async {
    var calls = 0;
    final client = MockClient((r) async {
      calls++;
      if (calls == 1) {
        return http.Response(
          jsonEncode(next(1)),
          200,
          headers: {'etag': '"known"'},
        );
      }
      expect(r.headers['If-None-Match'], '"known"');
      return http.Response('', 304);
    });
    await GameCatalog(prefs, client, seed).refresh();
    const key = 'games.public.linux.v1';
    final saved = jsonDecode(prefs.getString(key)!);
    saved['checked'] = '2000-01-01T00:00:00Z';
    await prefs.setString(key, jsonEncode(saved));
    final reload = GameCatalog(prefs, client, seed);
    await reload.refresh();
    expect(reload.stale, false);
    expect(calls, 2);
    await GameCatalog(prefs, client, seed).refresh();
    expect(calls, 2);
  });
  test(
    'refresh of a sibling game cannot leave old EOS release installable',
    () async {
      var calls = 0;
      final client = MockClient((r) async {
        if (r.url != GameCatalog.endpoint) {
          throw StateError('Unexpected binary request');
        }
        calls++;
        return http.Response(jsonEncode(next(calls)), 200);
      });
      final cat = GameCatalog(prefs, client, seed);
      final lib = Library(
        preferences: prefs,
        device: Device(),
        github: GitHub(client: client),
        gameCatalog: cat,
      );
      addTearDown(lib.dispose);
      final a = LinuxGame(lib, eos, store: Empty())..dev = true;
      final b = LinuxGame(lib, fighter, store: Empty())..dev = true;
      addTearDown(a.dispose);
      addTearDown(b.dispose);
      await a.refresh();
      expect(a.offer?.version, '5.1.0');
      expect(a.canInstall, true);
      await b.refresh();
      expect(cat.current.entries['elemental']!.version, '5.2.0');
      expect(a.canInstall ? a.offer?.version : '5.2.0', '5.2.0');
    },
  );
  test(
    'offline first startup never installs, reports stale and keeps bundled metadata',
    () async {
      var calls = 0;
      final client = MockClient((r) async {
        calls++;
        expect(r.url, GameCatalog.endpoint);
        throw const SocketException('offline');
      });
      final cat = GameCatalog(prefs, client, seed);
      final lib = Library(
        preferences: prefs,
        device: Device(),
        github: GitHub(client: client),
        gameCatalog: cat,
      );
      addTearDown(lib.dispose);
      final g = LinuxGame(lib, eos, store: Empty())..dev = true;
      addTearDown(g.dispose);
      await g.refresh();
      expect(cat.stale, true);
      expect(calls, 1);
      expect(g.action, isNull);
      expect(g.offer!.version, baseline.entries['elemental']!.version);
      expect(
        g.cachedCatalog,
        isTrue,
        reason: 'No current online release check was possible',
      );
    },
  );
}
