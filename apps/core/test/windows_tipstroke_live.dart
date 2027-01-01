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
import 'package:crypto/crypto.dart' show sha256;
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
  '0.1.4-dev.220811764',
  972902603,
  46878701,
  '24ba105ba3eb3b0b4549887c32fcb29ed6cc1e510293e902c357d318eb7422e4',
  '55a94bd45746af3ad7d01cd26d937f7ba0a52caac4f15d46f5a3e88565f03b22',
);
const _tipTarget = _Pin(
  '0.1.4-dev.220813904',
  973360217,
  46877167,
  'cc3c44a9d73e730e02e4af2b1f99ff8e9ee3d5ecce6d827db4123e48269734dd',
  '9be8e8e0f73c212fe0155882e44ce8ede559a6af310c5fee34b08e5222646b51',
);

class _Public extends http.BaseClient {
  _Public(this.feed, this.allowed);
  final Uri feed;
  final Set<Uri> allowed;
  final _client = IOClient();
  final assets = <Uri>[];
  int checks = 0;
  bool offline = false;
  bool fail=false;
  List<int>? _candidate;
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
      if (offline) {
        return Future.value(http.StreamedResponse(const Stream.empty(), 503));
      }
      final staged = _candidate;
      if (staged != null) {
        // Only substitute the proposed feed. Both installers come from GitHub.
        return Future.value(
          http.StreamedResponse(
            Stream.value(staged),
            200,
            contentLength: staged.length,
          ),
        );
      }
    } else if (allowed.contains(u)) {
      if(fail)return Future.value(http.StreamedResponse(const Stream.empty(),404));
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

  // Before promotion, append one reviewed release to the exact live r16.
  // After promotion both catalog responses come from the live r17 endpoint.
  Future<String> previous(_Pin base, _Pin next) async {
    final res = await send(http.Request('GET', feed)..followRedirects = false)
        .timeout(const Duration(seconds: 20));
    expect(res.statusCode, 200);
    final bytes = <int>[];
    await for (final chunk in res.stream.timeout(const Duration(seconds: 20))) {
      expect(bytes.length + chunk.length, lessThanOrEqualTo(gameFeedLimit));
      bytes.addAll(chunk);
    }
    const before =
        '2fad15dc7ac8734caffd51083c5e79d0d358c6efb5786e302cc14a7df66a9416';
    const after =
        '80c6713a207eee5fd9ee4085e87504b8b35f74f3db56bf0f11071ee5675094ca';
    final hash = sha256.convert(bytes).toString();
    expect(hash, anyOf(before, after));
    final doc = jsonDecode(utf8.decode(bytes)) as Map;
    final rows = doc['releases'] as List;
    const json = JsonEncoder.withIndent('  ');
    String canonical() => '${doc['revision']==16 ? json.convert(doc) : jsonEncode(doc)}\n';
    if (hash == before) {
      rows.add(
        jsonDecode(
          File('test/fixtures/tipstroke-220813904.json').readAsStringSync(),
        ),
      );
      doc['revision'] = 17;
      _candidate = utf8.encode(canonical());
      // ignore: avoid_print
      print('Catalog mode: live v3 r16 plus staged row, both ZIPs live');
    } else {
      // ignore: avoid_print
      print('Catalog mode: live v3 r17, both ZIPs live');
    }
    final candidate = canonical();
    expect(sha256.convert(utf8.encode(candidate)).toString(), after);
    final seed = WindowsFeed.parse(
      File('assets/windows-v1.json').readAsStringSync(),
    );
    expect(rows.removeLast()['release']['id'], next.id);
    doc['revision'] = 16;
    final prior = canonical();
    expect(sha256.convert(utf8.encode(prior)).toString(), before);
    final old = WindowsFeed.parse(prior, previous: seed);
    final fresh = WindowsFeed.parse(candidate, previous: old);
    expect(old.offer('tipstroke', true)?.id, base.id);
    expect(fresh.offer('tipstroke', true)?.id, next.id);
    for (final version in [old, fresh]) {
      expect(version.offer('tipstroke', false)?.id, 966435386);
      expect(version.offer('tipstroke', false)?.version, '0.1.3');
    }
    for (final pin in [base, next]) {
      final release = fresh.builds
          .singleWhere((b) => b.release.id == pin.id)
          .release;
      expect(release.indexDigest, 'sha256:${pin.payload}');
    }
    return prior;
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
      final profile = await Directory(env['LOCALAPPDATA']!)
          .createTemp('Core QA ');
      addTearDown(() => profile.delete(recursive: true));
      final earlier=Uri.parse('https://github.com/khonager/TipStroke/releases/download/windows-v0.1.4-dev.220807497/TipStroke-Windows-x64.zip');
      final client = _Public(WindowsCatalog.endpoint, {earlier,base.url, next.url});
      final previous = await client.previous(base, next);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final project =
          (jsonDecode(File('assets/catalog.json').readAsStringSync()) as List)
              .cast<Map<String, dynamic>>()
              .map(Project.fromJson)
              .singleWhere((p) => p.id == id)
              .windowsReleaseProject;
      final start=jsonDecode(previous) as Map;
      (start['releases'] as List).removeLast();
      start['revision']=15;
      final lib = Library(
        preferences: prefs,
        github: GitHub(client: client),
        device: Device(),
        windowsCatalog: WindowsCatalog(prefs,client,jsonEncode(start)),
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
      expect(games.keepPrevious(item),false);
      await games.setKeepPrevious(item,true);
      final earliest=games.localOffer(project,true)!;
      expect(earliest.version,'0.1.4-dev.220807497');
      await games.installLocal(project,approved:earliest);
      expect(await games.installed(item),earliest.version,reason:games.status);
      final oldest=games.verifiedExecutable!;
      expect(client.assets,[earlier]);
      client.assets.clear();
      client._candidate=utf8.encode(previous);
      await lib.windowsCatalog!.refresh(force:true);
      client._candidate=null;
      expect(client.checks,2);
      
      final first = games.localOffer(project, true)!;
      client.fail=true;
      await games.installLocal(project,approved:first);
      expect(await games.installed(item),earliest.version);
      expect(oldest.existsSync(),true);
      client.fail=false;
      final manualCopy=File('${profile.path}/Manual.txt')..writeAsStringSync('manual');
      
      base.verify(first);
      expect(await games.installed(item), earliest.version);
      await games.installLocal(project, approved: first);
      expect(await games.installed(item), base.version, reason: games.status);
      final old = games.verifiedExecutable!;expect(oldest.existsSync(),isTrue);
      expect(client.assets, [base.url]);
      await queue.scan();
      expect(client.checks, 3);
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
          if(version==next.version){
            await expectLater(games.uninstallManaged(item,next.version),throwsA(anything));
            expect(image.existsSync(),isTrue);
          }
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
      expect(oldest.existsSync(), isFalse);
      expect(old.existsSync(), isTrue,reason:'Ownership pruning deferred: ${games.cleanupDeferred}');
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
      final cached = WindowsCatalog(prefs, client, previous);
      addTearDown(cached.dispose);
      expect(cached.current.revision, 17);
      expect(cached.current.offer(id, true)?.id, next.id);
      await cached.refreshQuietly();
      expect(client.checks, 3);
      client.offline = true;
      await cached.refresh(force: true);
      expect(cached.stale, isTrue);
      expect(cached.current.offer(id, true)?.id, next.id);
      expect(cached.current.offer(id, false)?.version, '0.1.3');
      await cached.refreshQuietly();
      expect(client.checks, 4);
      final manual=File('${current.parent.path}/unknown-save.txt')..writeAsStringSync('keep');
      await expectLater(reopened.uninstallManaged(item,next.version),throwsA(anything));
      expect(manual.readAsStringSync(),'keep');
      manual.deleteSync();
      expect(await reopened.installed(item),next.version);
      final destination=await Directory.systemTemp.createTemp('core-dest-');
      addTearDown(()=>destination.delete(recursive:true));
      await reopened.moveInstallation(item,destination.path,next.version);
      expect(await reopened.installed(item),next.version);
      expect(reopened.verifiedExecutable!.path,startsWith(destination.path));
      final activeRoot=Directory(reopened.location(item,next.version)).parent;
      final missing=activeRoot.renameSync('${activeRoot.path}-offline');
      try{
        await expectLater(reopened.uninstallManaged(item,next.version),throwsA(anything));
      }finally{missing.renameSync(activeRoot.path);}
      expect(await reopened.installed(item),next.version);
      await reopened.uninstallManaged(item,next.version);
      expect(manualCopy.readAsStringSync(),'manual');
      stdout.writeln('PASS three releases, one previous, failed transfer, missing drive simulation, manual sentinel');
      expect(await reopened.installed(item),isNull);
      expect(await save.readAsString(),'preserve');
      stdout.writeln('PASS prune, reject unknown, move, uninstall, save');
      stdout.writeln('PASS same process managed upgrade, native windows, open-app block, one target transfer, save, stable, stale cache and backoff');
      expect(client.assets, [base.url, next.url]);
    },
    timeout: const Timeout(Duration(minutes: 6)),
  );
}
