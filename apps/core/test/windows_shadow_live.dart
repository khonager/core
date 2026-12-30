// Opt-in, disposable Windows runner only. This file is not in the default
// *_test.dart discovery set. No GitHub identity or private catalog is used.
import 'dart:convert';
import 'dart:io';

import 'package:core_app/data/game_catalog.dart';
import 'package:core_app/data/github.dart';
import 'package:core_app/data/library.dart';
import 'package:core_app/data/linux_download.dart' show LinuxBuild;
import 'package:core_app/data/update_queue.dart';
import 'package:core_app/data/windows_games.dart';
import 'package:core_app/data/windows_updates.dart';
import 'package:core_app/domain/game_feed.dart';
import 'package:core_app/domain/project.dart';
import 'package:core_app/platform/catalog_link.dart' show Item;
import 'package:core_app/platform/device.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Pin {
  const _Pin(this.version, this.id, this.bytes, this.hash, this.payload);
  final String version, hash, payload;
  final int id, bytes;

  Uri get url => Uri.parse(
    'https://github.com/khonager/core/releases/download/shadow-strike-arena-$version/ShadowStrikeArena-$version-Windows-x86_64.zip',
  );

  void verify(LinuxBuild b) {
    expect(b.dev, isTrue);
    expect(b.version, version);
    expect(b.assetId, id);
    expect(b.size, bytes);
    expect(b.digest, 'sha256:$hash');
    expect(b.publicDownload, url);
  }
}

const _shadowBase = _Pin(
  '0.5.8',
  968877504,
  43623589,
  '5fc437035b59598ff025f6bffc890d2039fdb13d5ff140ade8a0f79f73afd6ea',
  'e2965dc8cbaa3715823b6f96227efc0b336b3e92b4c60a244b1c6874f2de1a27',
);
const _shadowTarget = _Pin(
  '0.5.10',
  969408128,
  43627285,
  'a5948aef0dc7a493e59323633d64915fde8f335d19a6959650c4b85c5af52eae',
  '864935d2a63f1bde3a86d4e3ce81bf997e63f27b7053906701963cf19b5660d5',
);

class _Public extends http.BaseClient {
  _Public(this.feed, this.allowed);
  final Uri feed;
  final Set<Uri> allowed;
  final _client = IOClient();
  final assets = <Uri>[];
  int checks = 0;
  @override
  Future<http.StreamedResponse> send(http.BaseRequest r) {
    final u = r.url;
    if (r.method != 'GET' ||
        r.followRedirects ||
        r.headers.containsKey('Authorization') ||
        r.headers.containsKey('Cookie') ||
        u.scheme != 'https' ||
        u.userInfo.isNotEmpty ||
        u.port != 443) {
      throw StateError('Unexpected request policy');
    }
    if (u == feed) {
      checks++;
    } else if (allowed.contains(u)) {
      assets.add(u);
    } else if (!const {
      'release-assets.githubusercontent.com',
      'objects.githubusercontent.com',
    }.contains(u.host)) {
      throw StateError('Unexpected public origin');
    }
    return _client.send(r);
  }

  @override
  void close() => _client.close();

  // Recreate a client with only the previously published Windows history.
  // Validate the entire live document against Core's bundled floor first.
  // Production refresh must later append the exact target to that history.
  Future<String> previous(_Pin base, _Pin next) async {
    final res = await send(
      http.Request('GET', feed)..followRedirects = false,
    ).timeout(const Duration(seconds: 20));
    expect(res.statusCode, 200);
    final bytes = <int>[];
    await for (final chunk in res.stream.timeout(const Duration(seconds: 20))) {
      expect(bytes.length + chunk.length, lessThanOrEqualTo(gameFeedLimit));
      bytes.addAll(chunk);
    }
    final text = utf8.decode(bytes);
    final doc = jsonDecode(text) as Map;
    final rows = doc['windows'] as List;
    final seed = GameFeed.parse(
      File('assets/games-v1.json').readAsStringSync(),
    );
    final live = GameFeed.parse(text, previous: seed);
    expect(live.revision, greaterThanOrEqualTo(42));
    final game = live.entries['shadow-strike-arena']!;
    expect(game.version, next.version);
    expect(
      game.release.json['target_commitish'],
      'ba852b5400ada3986ff75a1e8a9464e33062eefa',
    );
    for (final pin in [base, next]) {
      final release = live.windows.singleWhere((b) => b.id == pin.id);
      expect(release.pack, 'sha256:${pin.payload}');
    }
    final split = rows.indexWhere((r) => r['id'] == next.id);
    expect(split, greaterThan(0));
    rows.removeRange(split, rows.length);
    doc['revision']--;
    return jsonEncode(doc);
  }
}

Future<void> _godot(File image, Directory profile, String version) async {
  expect(image.uri.pathSegments.last, 'ShadowStrikeArena.exe');
  final log = File('${profile.path}/boot-$version.log');
  final result = await Process.run(
    image.path,
    [
      '--headless',
      '--xr-mode',
      'off',
      '--verbose',
      '--log-file',
      log.path,
      '--fixed-fps',
      '60',
      '--quit-after',
      '300',
    ],
    workingDirectory: image.parent.path,
    environment: {'APPDATA': profile.path, 'LOCALAPPDATA': profile.path},
  ).timeout(const Duration(minutes: 1));
  expect(result.exitCode, 0);
  final text = log.readAsStringSync();
  expect(text, contains('Godot Engine'));
  expect(text, contains('main.gdc'));
  expect(text, contains('main.tscn'));
  expect(text, isNot(contains('SCRIPT ERROR:')));
  expect(text, isNot(contains('Failed loading resource')));
}

void main() {
  const item = Item.shadow,
      id = 'shadow-strike-arena',
      base = _shadowBase,
      next = _shadowTarget;
  test(
    'Managed Windows $id ${base.version} to ${next.version} with native launch',
    () async {
      final env = Platform.environment;
      expect(Platform.isWindows, isTrue);
      expect(env['GITHUB_ACTIONS'], 'true');
      expect(env['RUNNER_ENVIRONMENT'], 'github-hosted');
      expect(env['CORE_TEST_SHADOW_UPGRADE'], '1');
      expect(HttpOverrides.current, isNull);
      final prior = debugDefaultTargetPlatformOverride;
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      addTearDown(() => debugDefaultTargetPlatformOverride = prior);
      expect(Device().windowsX64, isTrue);
      final profile = await Directory(
        env['LOCALAPPDATA']!,
      ).createTemp('Core QA ');
      addTearDown(() => profile.delete(recursive: true));
      final client = _Public(GameCatalog.endpoint, {base.url, next.url});
      final previous = await client.previous(base, next);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final project =
          (jsonDecode(File('assets/catalog.json').readAsStringSync()) as List)
              .cast<Map<String, dynamic>>()
              .map(Project.fromJson)
              .singleWhere((p) => p.id == id)
              .windowsReleaseProject;
      final lib = Library(
        preferences: prefs,
        github: GitHub(client: client),
        device: Device(),
        gameCatalog: GameCatalog(prefs, client, previous),
      )..projects = [project];
      addTearDown(lib.dispose);
      expect(lib.github.connected, isFalse);
      await lib.rememberChannel(project, true);
      final games = WindowsGames(lib, profile: profile);
      final queue = UpdateQueue(
        WindowsUpdates(lib, manager: games),
        (_, _, _) async => false,
      );
      lib.updates = queue;
      // Godot may use either the child environment or the Windows roaming
      // known folder. Only accept a new game directory on this disposable runner.
      final roots = {profile.path, env['APPDATA']!}
          .map((p) => Directory('$p/Godot/app_userdata/Shadow Strike Arena'))
          .toList();
      final existingRoots = roots.where((p) => p.existsSync());
      expect(existingRoots, isEmpty);
      final first = games.localOffer(project, true)!;
      base.verify(first);
      expect(await games.installed(item), isNull);
      await games.installLocal(project, approved: first);
      expect(await games.installed(item), base.version, reason: games.status);
      final old = games.verifiedExecutable!;
      expect(client.assets, [base.url]);
      await queue.scan();
      expect(client.checks, 2);
      expect(lib.gameCatalog!.recentlyVerified, isTrue);
      next.verify(games.localOffer(project, true)!);
      expect(queue.rows.single.item.version, next.version);
      await lib.rememberChannel(project, false);
      await queue.scan(refresh: false);
      expect(queue.rows, isEmpty);
      await lib.rememberChannel(project, true);

      await _godot(old, profile, base.version);
      final userData = existingRoots.single;
      final save = File('${userData.path}/core-qa.sentinel');
      await save.create(exclusive: true);
      addTearDown(() => save.delete());
      await save.writeAsString('preserve', flush: true);
      await queue.scan(refresh: false);
      final job = queue.rows.single;
      expect(job.eligible, isTrue, reason: job.item.disabledReason);
      expect(job.item.installed, base.version);
      expect(job.item.version, next.version);
      await queue.start(job);
      expect(job.stage, UpdateStage.done, reason: job.message);
      expect(client.assets, [base.url, next.url]);
      expect(await games.installed(item), next.version, reason: games.status);
      final current = games.verifiedExecutable!;
      expect(old.existsSync(), isTrue);
      expect(FileSystemEntity.identicalSync(current.path, old.path), isFalse);
      expect(await save.readAsString(), 'preserve');
      await _godot(current, profile, next.version);
      expect(
        FileSystemEntity.identicalSync(
          existingRoots.single.path,
          userData.path,
        ),
        isTrue,
      );
      expect(await save.readAsString(), 'preserve');
      await queue.scan(refresh: false);
      expect(queue.rows, isEmpty);
      await expectLater(
        games.installLocal(project, approved: first),
        throwsStateError,
      );
      final reopened = WindowsGames(lib, profile: profile);
      addTearDown(reopened.dispose);
      expect(await reopened.installed(item), next.version);
      expect(
        FileSystemEntity.identicalSync(
          reopened.verifiedExecutable!.path,
          current.path,
        ),
        isTrue,
      );
      expect(client.assets, [base.url, next.url]);
    },
    timeout: const Timeout(Duration(minutes: 6)),
  );
}
