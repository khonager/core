// Explicit live qualification only. Regular Flutter tests never start an app.
import 'dart:convert';
import 'dart:io';

import 'package:core_app/data/game_catalog.dart';
import 'package:core_app/data/github.dart';
import 'package:core_app/data/library.dart';
import 'package:core_app/data/update_queue.dart';
import 'package:core_app/data/windows_games.dart';
import 'package:core_app/data/windows_updates.dart';
import 'package:core_app/domain/project.dart';
import 'package:core_app/domain/windows_app.dart';
import 'package:core_app/platform/catalog_link.dart' show Item;
import 'package:core_app/platform/device.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _base = '0.1.3';
const _baseImage = '0.1.3-dev.220715342';
const _target = '0.1.4-dev.220729217';

class _Windows extends Device {
  @override
  bool get windows => true;
  @override
  bool get windowsX64 => true;
  @override
  bool get linux => false;
  @override
  bool get android => false;
}

// Only the two pinned assets and GitHub's CDN are needed, even with no REST quota.
class _PublicDownloads extends http.BaseClient {
  final client = IOClient();
  final requested = <Uri>[];
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final url = request.url;
    if (request.headers.containsKey('authorization') ||
        request.followRedirects ||
        request.method != 'GET' ||
        url.scheme != 'https' ||
        url.port != 443 ||
        url.userInfo.isNotEmpty ||
        (!const {
              'release-assets.githubusercontent.com',
              'objects.githubusercontent.com',
            }.contains(url.host) &&
            !['v$_base', 'windows-v$_target'].any(
              (v) =>
                  url.toString() ==
                  'https://github.com/khonager/TipStroke/releases/download/$v/TipStroke-Windows-x64.zip',
            ))) {
      throw StateError('Unexpected network request');
    }
    if (url.host == 'github.com') requested.add(url);
    return client.send(request);
  }

  @override
  void close() => client.close();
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
      'CORE_QA_VERSION': version == _base ? _baseImage : version,
      'CORE_QA_CLOSE': close ? '1' : '0',
      'CORE_QA_CHILD': child?.toString() ?? '',
    },
  );
  expect(result.exitCode, 0, reason: result.stderr.toString());
  return close ? 0 : int.parse(result.stdout.toString().trim());
}

void main() {
  test(
    'TipStroke Windows x64 managed install, cross-drive move and verified update',
    () async {
      final env = Platform.environment;
      expect(Platform.isWindows, isTrue);
      expect(env['GITHUB_ACTIONS'], 'true');
      expect(env['RUNNER_ENVIRONMENT'], 'github-hosted');
      expect(env['CORE_TEST_WINDOWS_LOCATION'], '1');
      Future<Directory> sandbox(Directory parent) async {
        expect(parent.isAbsolute && parent.existsSync(), isTrue);
        final d = await parent.createTemp('Core test ');
        addTearDown(() => d.delete(recursive: true));
        return d;
      }

      final profile = await sandbox(Directory(env['LOCALAPPDATA']!));
      final other = await sandbox(Directory(env['RUNNER_TEMP']!));
      expect(
        profile.path[0].toUpperCase(),
        isNot(other.path[0].toUpperCase()),
        reason: 'This check requires two Windows drives.',
      );
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final earlier = jsonDecode(
        File('assets/windows-v1.json').readAsStringSync(),
      );
      final rows = earlier['releases'] as List;
      final split = rows.indexWhere(
        (row) =>
            row['release']['project'] == 'tipstroke' &&
            row['release']['version'] == _target,
      );
      expect(split, greaterThan(0));
      rows.removeRange(split + 1, rows.length);
      final seed = jsonEncode(earlier);
      rows.removeLast();
      earlier['revision']--;
      final client = _PublicDownloads();
      final catalog = WindowsCatalog(prefs, client, jsonEncode(earlier));
      final p =
          (jsonDecode(File('assets/catalog.json').readAsStringSync()) as List)
              .cast<Map<String, dynamic>>()
              .map(Project.fromJson)
              .singleWhere((p) => p.id == 'tipstroke')
              .windowsReleaseProject;
      final lib = Library(
        preferences: prefs,
        github: GitHub(client: client),
        device: _Windows(),
        windowsCatalog: catalog,
      )..projects = [p];
      addTearDown(lib.dispose);
      for (final github in [lib.github, lib.publicGitHub]) {
        github.restoreBudget(0, DateTime.now().add(const Duration(hours: 1)));
        expect(github.connected, isFalse);
      }
      await lib.rememberChannel(p, false);
      final opened = <Directory>[];
      final games = WindowsGames(
        lib,
        profile: profile,
        explorer: (dir) async {
          opened.add(dir);
        },
      );
      final originalDefault = games.defaultLocation;
      final source = await sandbox(Directory(env['LOCALAPPDATA']!));
      await games.setDefaultLocation(source.path);
      expect(
        FileSystemEntity.identicalSync(games.defaultLocation, source.path),
        isTrue,
      );
      final updates = UpdateQueue(
        WindowsUpdates(lib, manager: games),
        (_, _, _) async => false,
      );
      addTearDown(updates.dispose);
      final first = games.localOffer(p, false)!;
      expect(first.dev, isFalse);
      expect(first.version, _base);
      expect(first.assetId, 966435386);
      expect(first.size, 46595710);
      expect(first.sha, '023277d0c3ba4ad140e2f6633ee213d6a3d110e5');
      expect(
        first.digest,
        'sha256:87c2a13b07258914cbf191b6fc703f671b73628a60d5fcbe145902db74898774',
      );
      expect(await games.installed(Item.tipstroke), isNull);
      await games.installLocal(p, approved: first);
      expect(
        await games.installed(Item.tipstroke),
        _base,
        reason: games.status,
      );
      final old = games.verifiedExecutable!;
      Future<void> verifyFolder(
        Directory root,
        String version,
        File exe,
      ) async {
        final folder = Directory(games.location(Item.tipstroke, version));
        expect(
          folder.uri.pathSegments.lastWhere((s) => s.isNotEmpty),
          'TipStroke-$version',
        );
        expect(
          FileSystemEntity.identicalSync(folder.path, exe.parent.path),
          isTrue,
        );
        final managed = Directory('${root.path}/CoreManagedGames');
        expect(
          FileSystemEntity.identicalSync(
            folder.parent.parent.path,
            managed.path,
          ),
          isTrue,
        );
        await games.openFolder(Item.tipstroke);
        expect(
          FileSystemEntity.identicalSync(opened.single.path, folder.path),
          isTrue,
        );
        opened.clear();
      }

      await verifyFolder(source, _base, old);
      final save = File(
        '${env['APPDATA']!}/dev.tipstroke/TipStroke/flutter-ink-lab/core-qa-${profile.uri.pathSegments.lastWhere((s) => s.isNotEmpty)}.sentinel',
      );
      await save.parent.create(recursive: true);
      await save.create(exclusive: true);
      addTearDown(() => save.delete());
      await save.writeAsString('untouched');
      catalog.current = WindowsFeed.parse(seed, previous: catalog.current);
      await updates.scan(refresh: false);
      expect(updates.rows, isEmpty);
      await lib.rememberChannel(p, true);
      final next = games.localOffer(p, true)!;
      expect(next.version, _target);
      expect(next.assetId, 966622035);
      expect(next.size, 46742847);
      expect(next.sha, 'd83ed623598cb43c3e9592e4889f0962a28768d6');
      expect(
        next.digest,
        'sha256:8b8cee51c8428bafc8ea34354f5de904e302874496144b7928d49d10c8fdb843',
      );

      Future<void> launch(
        String version,
        File image, {
        Future<void> Function()? whileRunning,
      }) async {
        expect(image.uri.pathSegments.last, 'tipstroke.exe');
        int? child;
        await games.launchLocal(p, version);
        try {
          child = await _window(image, version, close: false);
          expect(child, greaterThan(0));
          expect(windowsExecutableIdle(image), isFalse);
          await whileRunning?.call();
        } finally {
          await _window(image, version, close: true, child: child);
        }
        expect(windowsExecutableIdle(image), isTrue);
      }

      await launch(
        _base,
        old,
        whileRunning: () async {
          await updates.scan(refresh: false);
          expect(updates.rows.single.eligible, isFalse);
          await updates.start();
          expect(client.requested, [first.publicDownload]);
          await expectLater(
            games.moveInstallation(Item.tipstroke, other.path, _base),
            throwsA(isA<WindowsMoveFailure>()),
          );
          expect(old.existsSync(), isTrue);
          expect(
            other
                .listSync(recursive: true, followLinks: false)
                .whereType<File>(),
            isEmpty,
          );
          await verifyFolder(source, _base, old);
        },
      );
      final phases = <String>[];
      void stopAt(WindowsGames manager, String phase) {
        manager.interruption = (value) {
          if (value == phase) {
            phases.add(value);
            throw StateError('Injected interruption at $value');
          }
        };
      }

      WindowsGames restart() {
        final manager = WindowsGames(lib, profile: profile);
        addTearDown(manager.dispose);
        return manager;
      }

      const title = Item.tipstroke;
      for (final point in ['prepared', 'moved']) {
        stopAt(games, point);
        await expectLater(
          games.moveInstallation(title, other.path, _base),
          throwsA(isA<WindowsMoveFailure>()),
        );
        games.interruption = null;
        expect(phases.last, point);
        final restored = restart();
        expect(await restored.installed(title), _base);
        expect(await restored.installed(title), _base);
        expect(old.existsSync(), point == 'prepared');
      }

      expect(await games.installed(Item.tipstroke), _base);
      final moved = games.verifiedExecutable!;

      expect(old.existsSync(), isFalse);
      await verifyFolder(other, _base, moved);
      await games.setDefaultLocation(null);
      expect(games.defaultLocation, originalDefault);
      final reopened = WindowsGames(lib, profile: profile);
      try {
        expect(await reopened.installed(Item.tipstroke), _base);
        expect(
          FileSystemEntity.identicalSync(
            reopened.verifiedExecutable!.path,
            moved.path,
          ),
          isTrue,
        );
      } finally {
        reopened.dispose();
      }
      await launch(_base, moved);
      expect(await games.setKeepPrevious(title, true), isTrue);
      expect(restart().keepPrevious(title), isTrue);
      await updates.scan(refresh: false);
      final job = updates.rows.single;
      expect(job.eligible, isTrue, reason: job.item.disabledReason);
      expect(job.item.installed, _base);
      expect(job.item.version, _target);
      await updates.start();
      expect(job.stage, UpdateStage.done, reason: job.message);
      expect(
        await games.installed(Item.tipstroke),
        _target,
        reason: games.status,
      );
      final current = games.verifiedExecutable!;
      expect(current.path, isNot(old.path));
      expect(client.requested, [first.publicDownload, next.publicDownload]);
      await verifyFolder(other, _target, current);
      expect(
        FileSystemEntity.identicalSync(
          current.parent.parent.path,
          moved.parent.parent.path,
        ),
        isTrue,
      );
      for (final previous in [source, profile]) {
        expect(
          previous
              .listSync(recursive: true, followLinks: false)
              .whereType<File>()
              .where((e) => e.uri.pathSegments.last == 'tipstroke.exe'),
          isEmpty,
        );
      }
      expect(moved.existsSync(), isTrue);
      await launch(_target, current);
      await lib.rememberChannel(p, false);
      await expectLater(
        games.installLocal(p, approved: first),
        throwsStateError,
      );
      expect(await save.readAsString(), 'untouched');
      await updates.scan(refresh: false);
      expect(updates.rows, isEmpty);
      expect(await games.installed(Item.tipstroke), _target);
      final marker = File('${profile.path}/CoreManagedGames/Manual-copy.txt')
        ..writeAsStringSync('keep');
      final ledger = File(
        '${profile.path}/CoreManagedGames/.owned-tipstroke-v1.json',
      );
      final missing = ledger.renameSync('${ledger.path}.test');
      await expectLater(
        games.uninstallManaged(title, _target),
        throwsA(isA<WindowsMoveFailure>()),
      );
      expect(current.existsSync(), isTrue);
      missing.renameSync(ledger.path);
      for (final point in ['prepared', 'detached', 'committed']) {
        final mgr = restart();
        stopAt(mgr, point);
        await expectLater(
          mgr.uninstallManaged(title, _target),
          throwsStateError,
        );
        expect(phases.last, point);
        if (point != 'committed') {
          expect(await restart().installed(title), _target);
          expect(current.existsSync(), isTrue);
        }
      }
      for (final point in ['deleted', 'recorded']) {
        final mgr = restart();
        stopAt(mgr, point);
        await expectLater(mgr.installed(title), throwsStateError);
        expect(phases.last, point);
      }
      expect(await restart().installed(title), isNull);
      expect(await restart().installed(title), isNull);
      expect(current.existsSync(), isFalse);
      expect(moved.existsSync(), isFalse);
      expect(marker.readAsStringSync(), 'keep');
      expect(save.readAsStringSync(), 'untouched');
      stdout.writeln(
        'PASS cross-volume failure, switched root, receipt veto, idempotent restart $phases',
      );
    },
    timeout: const Timeout(Duration(minutes: 8)),
  );
}
