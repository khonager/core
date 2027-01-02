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
import 'package:core_app/domain/project.dart';
import 'package:core_app/platform/catalog_link.dart' show Item;
import 'package:core_app/platform/device.dart';
import 'package:crypto/crypto.dart';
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

final _jump = Platform.environment['CORE_TEST_PREVIEW40'] == '1';
final _base = _jump
    ? const _Pin(
        '0.6.16',
        986901303,
        52599215,
        '94bd1282b8edfe56739d1a8fbf387ac9e272d2288bd5a1e476b1cefa4fa6ef1b',
        'bcf2708bdede3b269bbd1e63731c3d396ca514e44a82c4c596d765be7ee0645b',
      )
    : const _Pin(
        '0.6.17',
        986956531,
        52609701,
        '23a3ec178d78bbafb7f1d1ff8da7176f9355450fac319386b8140d07c1128349',
        'caa069aca308ee7bf1d6ca16c676ecf8fe668b8e830b624ab95b6dcc26bd76c3',
      );

const _flat = _Pin(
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
  bool offline = false;
  int denied = 0;
  @override
  Future<http.StreamedResponse> send(http.BaseRequest r) {
    final u = r.url;
    if (offline) {
      denied++;
      throw StateError('Unexpected network request');
    }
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
}

const _item = Item.shadow;
const _id = 'shadow-strike-arena';
const _folder = 'ShadowStrikeArena-Windows';
const _digest =
    '11169c87cbda4573db05f75d7aa8d9da487c9ad97189a96259e80e3a7144a2ec';
const _pack =
    '30965bac6151b7b02686e1bef62f6f84106c2f3f0c3d2013364ad4d896c21630';

// SHA-256 of sorted UTF-8 lines: archive path, length and raw SHA-256,
// tab-delimited and LF terminated. Independently derived from publisher ZIP.
const _inventory =
    '05fb5efb10b780f7aa44812672de660da36b88c18da68d0bc90da8067c28f082';

Future<void> _verifyFiles(File exe, {String inventory = _inventory}) async {
  final root = exe.parent.parent;
  final files = <String, String>{};
  final dirs = <String>{};
  await for (final e in root.list(recursive: true, followLinks: false)) {
    final name = e.path.substring(root.path.length + 1).replaceAll('\\', '/');
    if (e is Directory) {
      dirs.add(name);
    } else {
      final file = e as File;
      files[name] =
          '${await file.length()}\t${await sha256.bind(file.openRead()).single}';
    }
  }
  expect(dirs, {_folder, '$_folder/purr'});
  expect(files, hasLength(16));
  final paths = files.keys.toList()..sort();
  final lines = paths.map((p) => '$p\t${files[p]}\n').join();
  expect(sha256.convert(utf8.encode(lines)).toString(), inventory);
}

Future<void> _native(File exe, Directory profile, String version) async {
  expect(exe.uri.pathSegments.last, 'ShadowStrikeArena.exe');
  final log = File('${profile.path}/boot-$version.log');
  final verify = version == '0.6.18';
  final result = await Process.run(
    exe.path,
    [
      '--headless',
      '--xr-mode',
      'off',
      '--verbose',
      '--log-file',
      log.path,
      '--fixed-fps',
      '60',
      if (verify) ...['--', '--verify'] else ...['--quit-after', '300'],
    ],
    workingDirectory: exe.parent.path,
    environment: {'APPDATA': profile.path, 'LOCALAPPDATA': profile.path},
  ).timeout(const Duration(minutes: 1));
  expect(result.exitCode, 0);
  final text = '${log.readAsStringSync()}\n${result.stdout}\n${result.stderr}';
  expect(text, contains('Godot Engine'));
  expect(text, contains('main.tscn'));
  expect(text, isNot(contains('SCRIPT ERROR:')));
  expect(text, isNot(contains('Failed loading resource')));
  if (verify) {
    expect(text, contains('SSA_VERIFY PASS tick=300'));
    expect(text, isNot(contains('SSA_VERIFY FAIL')));
    expect(text, isNot(contains("Can't open dynamic")));
  }
}

Future<void> _rejectDamage(WindowsGames games, Project p, File exe) async {
  final dll = File('${exe.parent.path}/purr/game.dll');
  final original = await dll.readAsBytes();
  final originalPath = dll.path;
  Future<void> reject() async {
    await expectLater(games.installed(_item), throwsA(anything));
    expect(games.verifiedExecutable, isNull);
  }

  final away = await dll.rename('${exe.parent.parent.parent.path}/qa-held.bin');
  try {
    await reject();
  } finally {
    await away.rename(originalPath);
  }
  try {
    await dll.writeAsBytes([...original]..[0] ^= 1, flush: true);
    await reject();
    // The production Play path must fail before Process.start.
    await expectLater(games.launchLocal(p, '0.6.18'), throwsA(anything));
  } finally {
    await dll.writeAsBytes(original, flush: true);
  }
  final extra = await File(
    '${exe.parent.path}/purr/qa-extra.txt',
  ).create(exclusive: true);
  try {
    await reject();
  } finally {
    await extra.delete();
  }
  final child = await Directory('${exe.parent.path}/purr/unlisted').create();
  try {
    await reject();
  } finally {
    await child.delete();
  }
  expect(await games.installed(_item), '0.6.18');
  await _verifyFiles(games.verifiedExecutable!);
}

void main() {
  final env = Platform.environment;
  final step = env['CORE_TEST_SHADOW_STEP'];
  test('Managed Windows ShadowStrike 0.6.18 ($step)', () async {
    expect(Platform.isWindows, isTrue);
    expect(env['GITHUB_ACTIONS'], 'true');
    expect(env['RUNNER_ENVIRONMENT'], 'github-hosted');
    expect(env['CORE_TEST_SHADOW_UPGRADE'], '1');
    expect(step, isIn(['seed', 'upgrade', 'legacy']));
    expect(HttpOverrides.current, isNull);
    final prior = debugDefaultTargetPlatformOverride;
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = prior);
    expect(Device().windowsX64, isTrue);

    final run = "${env['GITHUB_RUN_ID']}-${env['GITHUB_RUN_ATTEMPT']}";
    expect(run, matches(RegExp(r'^\d+-\d+$')));
    final profile = Directory(
      "${env['LOCALAPPDATA']}/Core QA ${_base.version} $run",
    );
    if (step == 'seed') {
      expect(profile.existsSync(), isFalse);
      await profile.create();
    } else {
      expect(profile.existsSync(), isTrue);
    }
    const target = _Pin('0.6.18', 987030444, 52615187, _digest, _pack);
    expect(target.id, greaterThan(_base.id));
    final client = _Public(GameCatalog.endpoint, {
      step == 'seed' ? _base.url : target.url,
    });
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final project =
        (jsonDecode(File('assets/catalog.json').readAsStringSync()) as List)
            .cast<Map<String, dynamic>>()
            .map(Project.fromJson)
            .singleWhere((p) => p.id == _id)
            .windowsReleaseProject;
    final catalog = GameCatalog(
      prefs,
      client,
      File('assets/games-v1.json').readAsStringSync(),
    );
    final lib = Library(
      preferences: prefs,
      github: GitHub(client: client),
      device: Device(),
      gameCatalog: catalog,
    )..projects = [project];
    addTearDown(lib.dispose);
    expect(lib.github.connected, isFalse);
    await lib.rememberChannel(project, true);
    await catalog.refresh(force: true);
    expect(catalog.recentlyVerified, isTrue);
    expect(client.checks, 1);
    final legacy = catalog.current.windows.lastWhere((w) => w.game == _id);
    expect(legacy.id, _flat.id);
    expect(legacy.pack, 'sha256:${_flat.payload}');
    expect(legacy.version, _flat.version);
    final resolved = catalog.current.windowsInstallers
        .where((w) => w.game == _id)
        .toList();
    expect(resolved.where((w) => w.id == _base.id), hasLength(1));
    final pin = step == 'upgrade' ? target : _base;
    expect(resolved.last.id, pin.id);
    expect(resolved.last.version, pin.version);
    expect(resolved.last.url, pin.url);
    expect(resolved.last.pack, 'sha256:${pin.payload}');
    expect(resolved.last.digest, 'sha256:${pin.hash}');
    expect(resolved.last.size, pin.bytes);
    final games = WindowsGames(lib, profile: profile);
    final queue = UpdateQueue(
      WindowsUpdates(lib, manager: games),
      (_, _, _) async => false,
    );
    lib.updates = queue;
    final selected = games.localOffer(project, true)!;
    final roots = {profile.path, env['APPDATA']!}
        .map((p) => Directory('$p/Godot/app_userdata/Shadow Strike Arena'))
        .where((r) => r.existsSync());
    File marker() =>
        File('${roots.single.path}/core-qa-${_base.version}-$run.sentinel');

    if (step == 'seed') {
      _base.verify(selected);
      expect(roots, isEmpty);
      expect(await games.installed(_item), isNull);
      await games.installLocal(project, approved: selected);
      expect(await games.installed(_item), _base.version, reason: games.status);
      final old = games.verifiedExecutable!;
      expect(client.assets, [_base.url]);
      await _verifyFiles(
        old,
        inventory: _jump
            ? '4ea2890b8b8f71564531b0ac590016b54c1585a225b66fe9ab1842367d5d7441'
            : 'b0fd5d09aabde7864fd98aca30f3615f7a74432bee44898821bd5aac4ecd01ed',
      );
      await _native(old, profile, _base.version);
      await marker().create(exclusive: true);
      await marker().writeAsString('preserve', flush: true);
      stdout.writeln(
        'PASS Core with ${_base.version} anonymous install ${_base.version}, native 300-frame launch, save marker',
      );
      return;
    }
    expect(await marker().readAsString(), 'preserve');
    if (step == 'legacy') {
      _base.verify(selected);
      await expectLater(
        games.installed(_item),
        throwsA(isA<WindowsCatalogBehind>()),
      );
      expect(games.verifiedExecutable, isNull);
      expect(client.assets, isEmpty);
      await _verifyFiles(
        File(
          '${profile.path}/CoreManagedGames/ShadowStrikeArena-0.6.18/$_folder/ShadowStrikeArena.exe',
        ),
      );
      stdout.writeln(
        'PASS Core with ${_base.version} refuses newer install without downgrade, launcher and 16 files intact',
      );
      return;
    }
    expect(games.keepPrevious(_item), isFalse);
    target.verify(selected);
    expect(selected.sha, 'e698d1835a47075de586cec3fbb6bb41484b7285');
    expect(games.localOffer(project, false)?.version, isNot(target.version));
    expect(await games.installed(_item), _base.version);
    final old = games.verifiedExecutable!;
    final oldOffer = LinuxBuild(
      version: _base.version,
      dev: true,
      size: _base.bytes,
      assetId: _base.id,
      digest: 'sha256:${_base.hash}',
      publicDownload: _base.url,
    );
    await expectLater(
      games.installLocal(project, approved: oldOffer),
      throwsStateError,
    );
    await lib.rememberChannel(project, false);
    await queue.scan(refresh: false);
    expect(queue.rows, isEmpty);
    await lib.rememberChannel(project, true);
    await queue.scan(refresh: false);
    final job = queue.rows.single;
    expect(job.item.installed, _base.version);
    expect(job.item.version, target.version);
    expect(job.eligible, isTrue, reason: job.item.disabledReason);
    expect(client.assets, isEmpty);
    // Abort on the last veto after the installer has already extracted,
    // checked all members and rechecked the old deployment.
    var checks = 0;
    games.updateGuard = (_, _) => ++checks == 1;
    try {
      await games.installLocal(project, approved: selected);
    } finally {
      games.updateGuard = null;
    }
    expect(checks, 2, reason: games.status);
    expect(await games.installed(_item), _base.version);
    expect(client.assets, [target.url]);
    expect(
      FileSystemEntity.identicalSync(old.path, games.verifiedExecutable!.path),
      isTrue,
    );
    expect(await marker().readAsString(), 'preserve');
    final root = old.parent.parent.parent;
    expect(
      root.listSync().where(
        (e) =>
            e.uri.pathSegments.where((s) => s.startsWith('.stage-')).isNotEmpty,
      ),
      isEmpty,
    );
    stdout.writeln(
      'PASS stale offer, Stable isolation and preactivation veto retained the verified previous installation',
    );
    // Cancel a real queue action at its first cancellable transfer stage.
    void cancel() {
      if (queue.current?.canCancel == true) queue.cancel(job);
    }

    queue.addListener(cancel);
    try {
      await queue.start(job);
    } finally {
      queue.removeListener(cancel);
    }
    expect(job.stage, UpdateStage.cancelled, reason: job.message);
    expect(await games.installed(_item), _base.version);
    expect(await marker().readAsString(), 'preserve');
    await Future.wait([queue.start(job), queue.start(job)]);
    expect(job.stage, UpdateStage.done, reason: job.message);
    expect(await games.installed(_item), target.version, reason: games.status);
    final current = games.verifiedExecutable!;
    expect(old.parent.parent.existsSync(), isFalse);
    expect(current.existsSync(), isTrue);
    expect(client.assets, [target.url]);
    await _verifyFiles(current);
    expect(await marker().readAsString(), 'preserve');
    await queue.scan(refresh: false);
    expect(queue.rows, isEmpty);
    stdout.writeln(
      'PASS cancellation, queue retry ${_base.version} to 0.6.18, duplicate tap and single transfer, current only and retained profile',
    );
    final clean = await profile.createTemp('fresh ');
    final fresh = WindowsGames(lib, profile: clean);
    addTearDown(fresh.dispose);
    expect(await fresh.installed(_item), isNull);
    await fresh.installLocal(project, approved: selected);
    expect(await fresh.installed(_item), target.version, reason: fresh.status);
    await _verifyFiles(fresh.verifiedExecutable!);
    expect(client.assets, [target.url, target.url]);
    client.offline = true;
    final reopened = WindowsGames(lib, profile: profile);
    addTearDown(reopened.dispose);
    expect(await reopened.installed(_item), target.version);
    expect(
      FileSystemEntity.identicalSync(
        reopened.verifiedExecutable!.path,
        current.path,
      ),
      isTrue,
    );
    await _native(current, profile, target.version);
    await _native(fresh.verifiedExecutable!, clean, target.version);
    await _rejectDamage(reopened, project, current);
    expect(await marker().readAsString(), 'preserve');
    expect(client.denied, 0);
    stdout.writeln(
      'PASS clean and upgraded 16/16 hashes, offline reopen, native 300-tick game tests, missing/altered DLL and extra content rejection',
    );
  }, timeout: const Timeout(Duration(minutes: 8)));
}
