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
Map<String, dynamic> witness() => {
  ...game(3),
  'id': 'gram-witness',
  'tag': 'mac-games-preview-4',
  'version': '1.0.0',
  'filename': 'GramWitness-1.0.0-macOS-universal.zip',
  'bundle': 'GramWitness.app',
  'bundleId': 'org.khonager.gramwitness',
  'executable': 'GramWitness',
};

String feed(int revision, List<Map<String, dynamic>> rows) => jsonEncode({
  'schema': 'core-macos-1',
  'revision': revision,
  'releases': rows,
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'Universal app must match both its known repository and architecture suffix',
    () {
      final record = {
        ...game(),
        'id': 'typesync',
        'bundle': 'typesync.app',
        'executable': 'typesync',
        'bundleId': 'de.khonager.typesync',
        'repo': 'khonager/TypeSync',
        'version': '1.1.22',
        'build': 646,
        'tag': 'v1.1.22-dev.646-macos.52289864742.1',
        'filename': 'TypeSync-1.1.22-dev.646-macOS-universal.zip',
      };
      expect(MacRelease.decode(record).arch, 'universal2');
      expect(
        () => MacRelease.decode({...record, 'arch': 'arm64'}),
        throwsFormatException,
      );
      expect(
        () => MacRelease.decode({...record, 'repo': 'khonager/core'}),
        throwsFormatException,
      );
    },
  );
  test(
    'Mac application policy pins each CPU, repository and archive layout',
    () {
      Map<String, Object> app(
        String id,
        String name,
        String bundle,
        String tag,
        String zip,
        String arch,
        int build,
        String version,
      ) => {
        ...game(),
        'id': id,
        'repo': 'khonager/$name',
        'version': version,
        'tag': tag,
        'filename': zip,
        'arch': arch,
        'build': build,
        'bundle': '$bundle.app',
        'bundleId': 'de.khonager.$id',
        'executable': bundle,
      };
      final majika = app(
        'majika',
        'Majika',
        'majika',
        'v1.0.0-dev.81-macos.52292087983.1',
        'Majika-1.0.0-dev.81-macOS-universal.zip',
        'universal2',
        81,
        '1.0.0',
      );
      final trace = {
        ...app(
          'trace',
          'Trace',
          'Trace',
          'macos-v0.1.0-dev.2',
          'Trace-macOS-arm64.zip',
          'arm64',
          2,
          '0.1.0',
        ),
        'bundleId': 'de.khonager.trace.macos.dev',
        'assetId': 2,
      };
      final valid = feed(1, [majika, trace]);
      expect(MacFeed.parse(valid, apps: true).entries.length, 2);
      expect(() => MacFeed.parse(valid), throwsFormatException);
      expect(
        () => MacFeed.parse(feed(1, [game()]), apps: true),
        throwsFormatException,
      );
      for (final patch in [
        {'bundle': 'Core.app'},
        {'executable': 'Core'},
        {'repo': 'khonager/Trace'},
        {'bundleId': 'de.khonager.trace.macos.dev'},
        {'arch': 'arm64'},
        {'tag': 'v1.0.0-dev.82-macos.52292087983.1'},
        {'filename': 'Majika-1.0.0-dev.81-macOS-universal.zip/other'},
        {'id': 'unai'},
        {'channel': 'stable'},
      ]) {
        expect(
          () => MacFeed.parse(
            feed(1, [
              {...majika, ...patch},
            ]),
            apps: true,
          ),
          throwsFormatException,
        );
      }
      expect(
        () => MacFeed.parse(
          feed(2, [
            majika,
            {
              ...trace,
              'build': 3,
              'assetId': 3,
              'sha256': 'b' * 64,
              'arch': 'universal2',
              'filename': 'Trace-macOS-universal.zip',
              'tag': 'macos-v0.1.0-dev.3',
            },
          ]),
          apps: true,
          previous: MacFeed.parse(valid, apps: true),
        ),
        throwsFormatException,
      );
    },
  );

  test(
    'Mac app outages, cache writes and replays cannot hide games and Core updates',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final disk = await Directory.systemTemp.createTemp('core-extra-mac-');
      addTearDown(() => disk.delete(recursive: true));
      final primaryCache = LinuxCatalogCache(disk, macApps: true);
      final secondaryCache = LinuxCatalogCache(
        disk,
        macApps: true,
        extra: true,
      );
      final seed = feed(0, []);
      final item = {
        ...game(),
        'id': 'typesync',
        'repo': 'khonager/TypeSync',
        'bundle': 'typesync.app',
        'bundleId': 'de.khonager.typesync',
        'executable': 'typesync',
        'version': '1.1.22',
        'build': 646,
        'assetId': 661,
        'filename': 'TypeSync-1.1.22-dev.646-macOS-universal.zip',
        'tag': 'v1.1.22-dev.646-macos.52289864742.1',
      };
      final requests = <Uri>[];
      var round = 0;
      MacManager open() {
        final httpClient = MockClient((req) async {
          expect(req.headers.containsKey('authorization'), false);
          expect(req.followRedirects, false);
          requests.add(req.url);
          if (req.url == MacCatalog.endpoint) {
            if (round == 3) return http.Response('', 503);
            return http.Response(
              feed(round + 1, [game(round + 1)]),
              200,
              headers: {'etag': '"main$round"'},
            );
          }
          expect(
            req.url,
            Uri.parse(
              'https://raw.githubusercontent.com/khonager/core/refs/heads/catalog/development-v1/macos-apps-v2.json',
            ),
          );
          if (round > 0) expect(req.headers['if-none-match'], '"additional"');
          if (round == 1) return http.Response(feed(3, [game()]), 200);
          if (round == 2) return http.Response(feed(1, [item]), 200);
          if (round == 3) return http.Response('', 304);
          return http.Response(
            feed(2, [item]),
            200,
            headers: {'etag': '"additional"'},
          );
        });
        return MacManager(
          MacCatalog(prefs, httpClient, seed, cache: primaryCache),
          apps: MacCatalog.apps(prefs, httpClient, seed, cache: secondaryCache),
          arm64: false,
        );
      }

      final first = open();
      await first.refresh();
      expect(requests.length, 2);
      expect(first.release('typesync', true)?.build, 646);
      expect(first.release('typesync', false), isNull);
      expect(first.release('elemental', true)?.build, 1);
      for (round = 1; round <= 2; round++) {
        await first.refresh(force: true);
        expect(first.stale('typesync'), true);
        expect(first.stale('elemental'), false);
        expect(first.apps!.current.revision, 2);
        expect(first.release('elemental', true)?.build, round + 1);
      }
      first.dispose();
      final restart = open();
      addTearDown(restart.dispose);
      expect(restart.release('typesync', true)?.build, 646);
      expect(restart.release('elemental', true)?.build, 3);
      await restart.refresh(force: true);
      expect(restart.stale('typesync'), false);
      expect(restart.stale('elemental'), true);
      expect(restart.release('typesync', true)?.build, 646);
      expect(restart.release('elemental', true)?.build, 3);
      expect(primaryCache.read(), isNot(secondaryCache.read()));
    },
  );

  test('UNAI host contract accepts only its Universal 2 layout', () {
    final r = {
      ...game(),
      'id': 'unai',
      'repo': 'khonager/UNAI',
      'bundle': 'UNAI.app',
      'bundleId': 'de.khonager.unai.macos.dev',
      'executable': 'UNAI',
      'version': '0.3.0',
      'build': 3,
      'tag': 'v0.3.0-dev.3-macos.52297972394.1',
      'filename': 'UNAI-0.3.0-dev.3-macOS-universal.zip',
      'arch': 'universal2',
    };
    expect(
      MacFeed.parse(feed(1, [r]), apps: true).entries['unai']!.arch,
      'universal2',
    );
    expect(() => MacFeed.parse(feed(1, [r])), throwsFormatException);
    for (final values in [
      {'repo': 'khonager/unai'},
      {'bundleId': 'de.khonager.unai'},
      {'id': 'unai-preview'},
      {'arch': 'arm64', 'filename': 'UNAI-0.3.0-dev.3-macOS-arm64.zip'},
      {'executable': 'unai'},
      {'filename': 'UNAI-latest.zip'},
    ]) {
      expect(() => MacRelease.decode({...r, ...values}), throwsFormatException);
    }
  });

  test('Only the public Universal Gram Witness game identity is eligible', () {
    final row = witness();
    final primary = feed(1, [row]);
    expect(MacFeed.parse(primary).entries.keys, ['gram-witness']);
    expect(() => MacFeed.parse(primary, apps: true), throwsFormatException);
    for (final field in {
      'id': 'gram',
      'repo': 'khonager/gram',
      'tag': 'gram-witness-1.0.0-preview.3',
      'filename': 'GramWitness-Android.apk',
      'bundle': 'Gram.app',
      'bundleId': 'org.khonager.gram',
      'executable': 'Gram',
      'channel': 'stable',
      'arch': 'arm64',
    }.entries) {
      expect(
        () => MacRelease.decode({...row, field.key: field.value}),
        throwsFormatException,
        reason: field.key,
      );
    }
  });

  test(
    'OriginGuessr binds only the reviewed Mac build and keeps its identity',
    () {
      final origin = {
        ...game(),
        'id': 'originguessr',
        'version': '1.0.0',
        'assetId': 55,
        'tag': 'mac-games-preview-5',
        'filename': 'OriginGuessr-1.0.0-macOS-universal.zip',
        'bundle': 'OriginGuessr.app',
        'bundleId': 'org.khonager.originguessr',
        'executable': 'OriginGuessr',
      };
      final previous = MacFeed.parse(feed(8, [game(), witness()]));
      final current = MacFeed.parse(
        feed(9, [game(), witness(), origin]),
        previous: previous,
      );
      expect(current.entries.length, 3);
      for (final field in {
        'bundleId': 'io.khonager.originguessr',
        'bundle': 'GramWitness.app',
        'executable': 'Core',
        'tag': 'originguessr-1.0.0',
        'arch': 'arm64',
        'repo': 'khonager/originguessr',
      }.entries) {
        expect(
          () => MacRelease.decode({...origin, field.key: field.value}),
          throwsFormatException,
        );
      }
      expect(
        () => MacFeed.parse(feed(10, [game(), origin]), previous: current),
        throwsFormatException,
      );
    },
  );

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
            'https://raw.githubusercontent.com/khonager/core/refs/heads/catalog/development-v1/macos-v2.json',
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
