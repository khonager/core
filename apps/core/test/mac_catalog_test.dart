import 'dart:convert';
import 'dart:io';

import 'package:core_app/data/game_catalog.dart';
import 'package:core_app/data/mac_manager.dart';
import 'package:core_app/domain/mac_release.dart';
import 'package:core_app/platform/catalog_cache_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> game([int build = 1]) => {
  'id': 'elemental',
  'repo': 'khonager/core',
  'tag': 'mac-games-preview-$build',
  'filename': 'Elemental-0.39.0-macOS-universal.zip',
  'bundle': 'Elemental.app',
  'executable': 'Elemental',
  'bundleId': 'org.khonager.elemental',
  'version': '0.39.0',
  'build': build,
  'channel': 'development',
  'arch': 'universal2',
  'commit': '1' * 40,
  'sha256': '$build' * 64,
  'size': 100,
  'assetId': build,
};
String feed(int revision, List<Map<String, dynamic>> rows) => jsonEncode({
  'schema': 'core-macos-1',
  'revision': revision,
  'releases': rows,
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Mac bootstrap and publication pins are valid', () {
    final seed = MacFeed.parse(File('assets/macos-v1.json').readAsStringSync());
    for (final release in seed.entries.values) {
      expect(release.url.host, 'github.com');
      expect(release.channel, 'development');
    }
  });
  test(
    'Client rejects foreign paths and identities, replay and conflicting pins',
    () {
      final accepted = MacFeed.parse(feed(1, [game()]));
      for (final field in <String, Object>{
        'id': 'gram',
        'repo': 'khonager/gram',
        'bundle': 'Core.app',
        'filename': '../Core.zip',
        'executable': 'bash',
        'url': 'https://example.org',
        'version': '0.34.0',
        'tag': 'latest',
        'channel': 'stable',
        'arch': 'arm64',
        'bundleId': 'dev.khonager.core',
        'sha256': 'b' * 63,
        'assetId': 0,
        'commit': 'main',
        'size': 512 * 1024 * 1024 + 1,
        'build': 0,
      }.entries) {
        expect(
          () => MacFeed.parse(
            feed(2, [
              {...game(2), field.key: field.value},
            ]),
          ),
          throwsFormatException,
          reason: field.key,
        );
      }
      for (final raw in [
        feed(0, []),
        feed(1, [game(2)]),
        feed(2, [game(), game()]),
        feed(2, [
          {...game(), 'sha256': '2' * 64},
        ]),
        feed(2, [
          {
            ...game(2),
            'version': '0.38.0',
            'filename': 'Elemental-0.38.0-macOS-universal.zip',
          },
        ]),
      ]) {
        expect(
          () => MacFeed.parse(raw, previous: accepted),
          throwsFormatException,
        );
      }
      expect(
        MacFeed.parse(
          feed(2, [game(2)]),
          previous: accepted,
        ).entries['elemental']!.build,
        2,
      );
    },
  );
  test(
    'Fixed Mac endpoint keeps accepted data through 304, malformed, concurrent rollback and restart',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final home = await Directory.systemTemp.createTemp('mac-feed-');
      addTearDown(() => home.delete(recursive: true));
      final cache = LinuxCatalogCache(home, macApps: true);
      final seed = feed(0, []);
      var calls = 0;
      final client = MockClient((req) async {
        expect(
          req.url,
          Uri.parse(
            'https://raw.githubusercontent.com/khonager/core/refs/heads/catalog/development-v1/macos-v1.json',
          ),
        );
        expect(req.headers.containsKey('authorization'), false);
        expect(req.followRedirects, false);
        calls++;
        if (calls == 2) {
          expect(req.headers['if-none-match'], '"one"');
          return http.Response('', 304);
        }
        if (calls == 3) return http.Response('{"not":"valid"}', 200);
        if (calls == 4) return http.Response(feed(2, [game(2)]), 200);
        return http.Response(
          feed(1, [game()]),
          200,
          headers: {'etag': '"one"'},
        );
      });
      MacCatalog create() => MacCatalog(prefs, client, seed, cache: cache);
      final first = create(), second = create();
      await first.refresh();
      await first.refresh();
      expect(calls, 1);
      await first.refresh(force: true);
      expect(first.stale, false);
      await first.refresh(force: true);
      expect(first.stale, true);
      expect(first.current.revision, 1);
      await second.refresh(force: true);
      await first.refresh(force: true);
      expect(first.current.revision, 2);
      expect(create().current.revision, 2);
      expect(LinuxCatalogCache(home).read(), isNull);
      expect(LinuxCatalogCache(home, windowsApps: true).read(), isNull);
      first.dispose();
      second.dispose();
    },
  );
  test(
    'Apple silicon-only releases cannot be downloaded on Intel or mistaken for Stable',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final raw = feed(1, [
        game(),
        {
          ...game(),
          'id': 'trans',
          'repo': 'khonager/Trans',
          'tag': 'v3.0.4-dev.424-macos.52286588132.1',
          'version': '3.0.4',
          'build': 424,
          'assetId': 23,
          'arch': 'arm64',
          'bundle': 'trans.app',
          'bundleId': 'de.khonager.trans.macos.dev',
          'executable': 'trans',
          'filename': 'Trans-3.0.4-dev.424-macOS-arm64.zip',
        },
      ]);
      for (final arm in [true, false]) {
        final service = MacManager(
          MacCatalog(
            prefs,
            MockClient((_) async => throw StateError('No network')),
            raw,
          ),
          arm64: arm,
        );
        expect(service.available('trans'), arm);
        expect(service.available('elemental'), true);
        expect(service.release('trans', false), isNull);
        expect(service.release('trans', true) != null, arm);
        service.dispose();
      }
    },
  );
}
