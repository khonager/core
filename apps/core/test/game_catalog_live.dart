// Optional live test. Uses a disposable profile, public release assets and
// a failed delta request to exercise the real full-archive fallback.
import 'dart:convert';
import 'dart:io';

import 'package:core_app/data/game_catalog.dart';
import 'package:core_app/data/github.dart';
import 'package:core_app/data/library.dart';
import 'package:core_app/data/linux_download.dart';
import 'package:core_app/data/linux_game.dart';
import 'package:core_app/domain/project.dart';
import 'package:core_app/platform/device.dart';
import 'package:core_app/platform/linux_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:shared_preferences/shared_preferences.dart';

class _PublicOnly extends http.BaseClient {
  final client = http.Client();
  final urls = <Uri>[];
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    final url = request.url;
    urls.add(url);
    if (request.headers.containsKey('Authorization') ||
        request.followRedirects ||
        !(url == GameCatalog.endpoint ||
            url.host == 'github.com' ||
            url.host == 'release-assets.githubusercontent.com')) {
      throw StateError('Only anonymous public downloads are allowed.');
    }
    if (url.path.endsWith('.delta.json')) {
      return Future.value(http.StreamedResponse(const Stream.empty(), 404));
    }
    return client.send(request);
  }

  @override
  void close() => client.close();
}

void main() {
  test(
    'Public fighter upgrade with a missing delta, unchanged client and no REST calls',
    () async {
      final home = await Directory.systemTemp.createTemp('core-live-feed-');
      addTearDown(() => home.delete(recursive: true));
      final store = LinuxStore(dataHome: home.path);
      final client = _PublicOnly();
      SharedPreferences.setMockInitialValues({
        'release.development.shadow-strike-arena': true,
      });
      final prefs = await SharedPreferences.getInstance();
      final seed = jsonDecode(
        File('test/fixtures/games-revision-1.json').readAsStringSync(),
      );
      final spec =
          (jsonDecode(File('assets/catalog.json').readAsStringSync()) as List)
              .singleWhere((g) => g['id'] == 'shadow-strike-arena');
      const tag = 'shadow-strike-arena-0.5.1';
      const sha = '12642b94c57d55eee56fb048bd48c123b46bb580';
      const file = {
        'name': 'ShadowStrikeArena-0.5.1-Linux-x86_64.tar.gz',
        'size': 36468059,
        'digest':
            'sha256:e23965a94fa704d6a25ed447a4d35bcb6fff7183111ad0c4e8d1151d6f78ed77',
        'id': 954440820,
      };
      final old = {'version': '0.5.1', 'tag': tag, 'sha': sha};
      spec['linuxX64']['publicRevision'] = {...old, ...file};
      final p = Project.fromJson(spec);
      seed['revision'] = 0;
      final games = seed['games'] as List;
      games.removeWhere((g) => g['id'] != 'elemental');
      games.add({
        'id': p.id,
        ...old,
        'assets': [file],
      });
      final catalog = GameCatalog(prefs, client, jsonEncode(seed));
      final lib = Library(
        preferences: prefs,
        device: Device(),
        github: GitHub(client: client),
        gameCatalog: catalog,
      );
      addTearDown(lib.dispose);
      final cache = Directory('${home.path}/cache');
      final before = LinuxBuild.catalog(catalog.current.entries[p.id]!);
      final prior = Platform.environment['CORE_TEST_FIGHT_LINUX_BASE'];
      final archive = prior != null
          ? File(prior)
          : await LinuxDownload(
              lib.publicGitHub,
              cache,
            ).fetch(p.linuxReleaseProject, before, (_) {});
      await store.install(
        id: p.id,
        name: p.name,
        executable: p.linuxX64!['executable'],
        requiredFiles: (p.linuxX64!['files'] as List).cast<String>(),
        archive: archive,
        digest: before.digest,
        size: before.size,
        version: before.version,
        dev: true,
        sha: sha,
        cancelled: () => false,
      );
      final game = LinuxGame(lib, p, store: store, cache: cache);
      addTearDown(game.dispose);
      await game.refreshLocal();
      expect(game.canInstall, false);
      final launcher = await store.verifiedShortcut(p.id, game.executable);
      expect(launcher, isNotNull);
      final save = File('${home.path}/world')..writeAsStringSync('saved');
      await game.refresh();
      expect(
        catalog.stale,
        false,
        reason: client.urls.map((u) => u.host).join(', '),
      );
      expect(game.canInstall, true);
      final target = game.offer!;
      expect(target.runnerDigest, isNotNull);
      await game.install();
      expect(game.problem, isNull);
      expect(game.installed?['digest'], target.digest);
      expect(game.installed?['version'], target.version);
      expect(game.canInstall, false);
      expect(await store.verifiedShortcut(p.id, game.executable), launcher);
      expect(save.readAsStringSync(), 'saved');
      if (target.deltaDigest != null) {
        expect(client.urls.any((u) => u.path.endsWith('.delta.json')), true);
      }
      expect(client.urls.contains(target.publicDownload), true);
      expect(client.urls.any((u) => u.host == 'api.github.com'), false);
    },
    timeout: const Timeout(Duration(minutes: 8)),
  );
}
