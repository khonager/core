import 'dart:convert';
import 'dart:io';

import 'package:core_app/data/game_catalog.dart';
import 'package:core_app/data/github.dart';
import 'package:core_app/data/library.dart';
import 'package:core_app/domain/game_feed.dart';
import 'package:core_app/platform/device.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Device extends Device {
  _Device(this.linux);
  @override
  final bool linux;
  @override
  bool get windowsX64 => !linux;
  @override
  bool get windows => !linux;
  @override
  bool get android => false;
}

void main() {
  const id = 'shadow-strike-arena';
  final raw = File('assets/shadow-v17.json').readAsStringSync();
  final old = File('assets/games-v1.json').readAsStringSync();
  test(
    'Native runtime catalog is separate and pinned to one Linux release',
    () {
      final feed = GameFeed.parse(raw, shadow: true);
      expect(feed.entries.keys, [id]);
      expect(feed.revision, 17);
      final legacy = File('assets/shadow-v1.json').readAsStringSync();
      expect(() => GameFeed.parse(legacy, shadow: true), throwsFormatException);
      expect(feed.entries[id]!.version, '0.6.16');
      expect(feed.windows, isEmpty);
      expect(() => GameFeed.parse(raw), throwsFormatException);
      expect(() => GameFeed.parse(old, shadow: true), throwsFormatException);
      for (final mutate in <void Function(Map)>[
        (m) => m['channel'] = 'stable',
        (m) => m['revision'] = 1,
        (m) => m['games'][0]['id'] = 'gram',
        (m) => m['games'][0]['version'] = '0.6.17',
        (m) => m['games'][0]['tag'] = 'shadow-strike-arena-0.5.10',
        (m) => m['games'][0]['sha'] = 'a' * 40,
        (m) => m['games'][0]['assets'][0]['name'] = 'game.so',
        (m) => m['games'][0]['assets'][0]['url'] = 'https://example.org',
        (m) => m['games'][0]['assets'][0]['digest'] = 'sha256:${'b' * 64}',
        (m) => m['games'][0]['assets'][0]['size']++,
        (m) => m['games'][0]['assets'][0]['id']++,
        (m) => m['games'][0]['assets'].add(m['games'][0]['assets'][0]),
        (m) => m['windows'] = [],
      ]) {
        final data = jsonDecode(raw) as Map;
        mutate(data);
        expect(
          () => GameFeed.parse(jsonEncode(data), shadow: true),
          throwsFormatException,
        );
      }
    },
  );
  test(
    'Linux alone selects the feed, a throttled refresh keeps the pinned release',
    () async {
      for (final linux in [false, true]) {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final seen = <http.Request>[];
        final client = MockClient((req) async {
          seen.add(req);
          return http.Response('', 429, headers: {'retry-after': '300'});
        });
        final common = GameCatalog(prefs, client, old);
        final shadow = GameCatalog.shadow(prefs, client, raw);
        final lib = Library(
          preferences: prefs,
          github: GitHub(client: client),
          device: _Device(linux),
          gameCatalog: common,
          shadowGames: shadow,
        );
        addTearDown(lib.dispose);
        expect(lib.gameFeedFor('elemental'), same(common));
        expect(lib.gameFeedFor(id), same(linux ? shadow : common));
        if (linux) {
          await Future.wait([shadow.refresh(), shadow.refresh()]);
          await shadow.refresh();
          expect(
            seen.single.url,
            GameCatalog.endpoint.resolve('shadow-v17.json'),
          );
          expect(seen.single.headers.containsKey('authorization'), false);
          expect(shadow.current.entries[id]!.version, '0.6.16');
        } else {
          expect(common.current.entries[id]!.version, isNot('0.6.16'));
          expect(seen, isEmpty);
        }
      }
    },
  );
}
