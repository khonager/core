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
import 'package:core_app/domain/game_feed.dart' show gameFeedLimit;
import 'package:core_app/domain/project.dart';
import 'package:core_app/domain/windows_app.dart';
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
    'https://github.com/khonager/TipStroke/releases/download/windows-v$version/TipStroke-Windows-x64.zip',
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

const _tipBase = _Pin(
  '0.1.4-dev.220759678',
  968884052,
  46764500,
  'feb4e97d4c61029c1b20dc168270bcc8659f5bc6b142e6600e12289e0849fa94',
  '13bb347cfc1aeddaee5acc2323f9ed048ce2076db53e62a7219c63c48860953a',
);
const _tipTarget = _Pin(
  '0.1.4-dev.220763676',
  969288128,
  46830267,
  'faf8ca46d867b963cbef31e751ffbae87de62f9409810a9b9a6b0d87ee4d2c89',
  '31ba4ccff337c9f05fdc9f051fe4e4e07a922d6e39a2ee79104415d961acb2c9',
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
    final rows = doc['releases'] as List;
    final seed = WindowsFeed.parse(
      File('assets/windows-v1.json').readAsStringSync(),
    );
    final live = WindowsFeed.parse(text, previous: seed);
    expect(live.revision, greaterThanOrEqualTo(9));
    expect(live.offer('tipstroke', true)?.id, next.id);
    for (final pin in [base, next]) {
      final release = live.builds
          .singleWhere((b) => b.release.id == pin.id)
          .release;
      expect(release.indexDigest, 'sha256:${pin.payload}');
    }
    final split = rows.indexWhere((r) => r['release']['id'] == next.id);
    expect(split, greaterThan(0));
    rows.removeRange(split, rows.length);
    doc['revision']--;
    return jsonEncode(doc);
  }
}

// The launcher detaches. Match the exact image in this test's unique profile.
// No network, catalog or application text becomes part of this fixed script.
Future<int> _window(
  File image,
  String version, {
  required bool close,
  int? child,
}) async {
  final result = await Process.run(
    'powershell.exe',
    [
      '-NoProfile',
      '-NonInteractive',
      '-Command',
      r'''
$ErrorActionPreference = 'Stop'
$expected = [IO.Path]::GetFullPath($env:CORE_QA_IMAGE)
for ($i = 0; $i -lt 100; $i++) {
  $matchesForTest = @(Get-Process -Name tipstroke -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $expected })
  if ($matchesForTest.Count -gt 1) { throw 'Duplicate managed process' }
  if ($matchesForTest.Count -eq 1) {
    $app = $matchesForTest[0]
    if ($env:CORE_QA_CLOSE -eq '1') {
      if ($env:CORE_QA_CHILD -and $app.Id -ne [int]$env:CORE_QA_CHILD) {throw 'Different process owns the managed window'}
      if (!$app.CloseMainWindow() -or !$app.WaitForExit(10000)) {
        if (!$app.HasExited -and $app.Path -eq $expected) { $app.Kill(); $app.WaitForExit() }
        if (!$app.HasExited) { throw 'Could not stop disposable preview' }
      }
      exit 0
    }
    if ($app.MainModule.FileVersionInfo.ProductVersion -ne $env:CORE_QA_VERSION) { throw 'Wrong Windows image' }
    if ($app.MainWindowHandle.ToInt64() -ne 0 -and $app.Responding) {
      Start-Sleep -Seconds 5
      $app.Refresh()
      if (!$app.HasExited -and $app.MainWindowHandle.ToInt64() -ne 0 -and $app.Responding) { Write-Output $app.Id; exit 0 }
    }
  }
  Start-Sleep -Milliseconds 300
}
throw 'Managed window unavailable'
''',
    ],
    environment: {
      'CORE_QA_IMAGE': image.path,
      'CORE_QA_VERSION': version,
      'CORE_QA_CLOSE': close ? '1' : '0',
      'CORE_QA_CHILD': child?.toString() ?? '',
    },
  );
  expect(result.exitCode, 0, reason: result.stderr.toString());
  return close ? 0 : int.parse(result.stdout.toString().trim());
}

void main() {
  const item = Item.tipstroke,
      id = 'tipstroke',
      base = _tipBase,
      next = _tipTarget;
  test(
    'Managed Windows $id ${base.version} to ${next.version} with native launch',
    () async {
      final env = Platform.environment;
      expect(Platform.isWindows, isTrue);
      expect(env['GITHUB_ACTIONS'], 'true');
      expect(env['RUNNER_ENVIRONMENT'], 'github-hosted');
      expect(env['CORE_TEST_TIPSTROKE_UPGRADE'], '1');
      expect(HttpOverrides.current, isNull);
      final prior = debugDefaultTargetPlatformOverride;
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      addTearDown(() => debugDefaultTargetPlatformOverride = prior);
      expect(Device().windowsX64, isTrue);
      final profile = await Directory(
        env['LOCALAPPDATA']!,
      ).createTemp('Core QA ');
      addTearDown(() => profile.delete(recursive: true));
      final client = _Public(WindowsCatalog.endpoint, {base.url, next.url});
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
        windowsCatalog: WindowsCatalog(prefs, client, previous),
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
      final save = File(
        '${env['APPDATA']!}/dev.tipstroke/TipStroke/flutter-ink-lab/core-qa-${profile.uri.pathSegments.lastWhere((s) => s.isNotEmpty)}.sentinel',
      );
      await save.parent.create(recursive: true);
      await save.create(exclusive: true);
      addTearDown(() => save.delete());
      await save.writeAsString('preserve');
      final first = games.localOffer(project, true)!;
      base.verify(first);
      expect(await games.installed(item), isNull);
      await games.installLocal(project, approved: first);
      expect(await games.installed(item), base.version, reason: games.status);
      final old = games.verifiedExecutable!;
      expect(client.assets, [base.url]);
      await queue.scan();
      expect(client.checks, 2);
      expect(lib.windowsCatalog!.recentlyVerified, isTrue);
      next.verify(games.localOffer(project, true)!);
      expect(queue.rows.single.item.version, next.version);
      await lib.rememberChannel(project, false);
      await queue.scan(refresh: false);
      expect(queue.rows, isEmpty);
      await lib.rememberChannel(project, true);

      Future<void> launch(File image, String version) async {
        expect(windowsExecutableIdle(image), isTrue);
        expect(image.uri.pathSegments.last, 'tipstroke.exe');
        int? child;
        await games.launchLocal(project, version);
        try {
          child = await _window(image, version, close: false);
          expect(child, greaterThan(0));
          expect(windowsExecutableIdle(image), isFalse);
          if (version == base.version) {
            await queue.scan(refresh: false);
            expect(queue.rows.single.eligible, isFalse);
            await queue.start();
            expect(client.assets, [base.url]);
          }
        } finally {
          await _window(image, version, close: true, child: child);
        }
        expect(windowsExecutableIdle(image), isTrue);
      }

      await launch(old, base.version);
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
      expect(current.path, isNot(old.path));
      expect(old.existsSync(), isTrue);
      await launch(current, next.version);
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
      expect(reopened.verifiedExecutable?.path, current.path);
      expect(client.assets, [base.url, next.url]);
    },
    timeout: const Timeout(Duration(minutes: 6)),
  );
}
