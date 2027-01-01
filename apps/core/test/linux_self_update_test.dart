import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:core_app/platform/linux_self_update.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

const _old = '1234567890123456789012345678901234567890';
const _new = 'abcdef1234abcdef1234abcdef1234abcdef1234';
const _version = '0.1.0-dev.9';

// Exercise the real installer and installed launcher, using local x64 native
// commands as stand-ins. No test executes shell code from the update archive.
void main() {
  if (Abi.current() != Abi.linuxX64) return;

  late Directory root;
  late String home, base, launch, next, old;
  late Map<String, String> environment;
  late LinuxSelfUpdate updater;
  late File archive;

  File write(String path, String text) => File(path)
    ..createSync(recursive: true)
    ..writeAsStringSync(text);

  void seal(String path) {
    final names =
        Directory(path)
            .listSync(recursive: true, followLinks: false)
            .whereType<File>()
            .map((e) => e.path.substring(path.length + 1))
            .where((name) => name != 'SHA256SUMS')
            .toList()
          ..sort();
    write(
      '$path/SHA256SUMS',
      names
          .map(
            (name) =>
                '${sha256.convert(File('$path/$name').readAsBytesSync())}  ./$name\n',
          )
          .join(),
    );
  }

  void bundle(String path, {required bool personal}) {
    write(
      '$path/VERSION',
      personal
          ? 'Core 0.1.0-dev.8\nSource $_old\n'
          : 'Core $_version\nSource $_new\n',
    );
    File(
      personal ? '/usr/bin/true' : '/usr/bin/grep',
    ).copySync('$path/core_app');
    Directory('$path/lib').createSync();
    for (final lib in [
      'app',
      'flutter_linux_gtk',
      'dartjni',
      'flutter_secure_storage_linux_plugin',
      'url_launcher_linux_plugin',
    ]) {
      File('/usr/bin/true').copySync('$path/lib/lib$lib.so');
    }
    write('$path/data/icudtl.dat', 'native data');
    write('$path/data/flutter_assets/assets/catalog.json', '[]');
    if (personal) {
      File('../../scripts/install-core-linux.sh').copySync('$path/install.sh');
      write('$path/offline/Example-Linux-x86_64.tar.gz', 'archive');
      write('$path/offline/game.png', 'private icon');
    } else {
      write('$path/install.sh', '#!/bin/sh\ntouch "$home/untrusted"\n');
    }
    seal(path);
  }

  void pack({String? transform}) {
    final result = Process.runSync('tar', [
      '--sort=name',
      if (transform != null) '--transform=$transform',
      '-czf',
      archive.path,
      '-C',
      root.path,
      'Core-Deck',
    ]);
    expect(result.exitCode, 0, reason: result.stderr);
  }

  Future<void> stage({
    String? digest,
    int? size,
    String? sha,
    String? version,
  }) => updater.stage(
    archive: archive,
    digest: digest ?? 'sha256:${sha256.convert(archive.readAsBytesSync())}',
    size: size ?? archive.lengthSync(),
    sha: sha ?? _new,
    version: version ?? _version,
  );

  LinuxSelfUpdate from(String path) => LinuxSelfUpdate(
    home: home,
    executable: File('$path/core_app').resolveSymbolicLinksSync(),
  );

  String active() => Link('$base/current').targetSync();

  setUp(() {
    root = Directory.systemTemp.createTempSync('core update ');
    home = '${root.path}/home';
    base = '$home/.local/share/khonager/core-deck';
    launch = '$home/.local/bin/core-deck';
    next = '${root.path}/Core-Deck';
    archive = File('${root.path}/update.tar.gz');
    environment = {'HOME': home, 'XDG_DATA_HOME': '$home/.local/share'};
    final initial = '${root.path}/existing';
    bundle(initial, personal: true);
    final result = Process.runSync('/bin/bash', [
      '$initial/install.sh',
    ], environment: environment);
    expect(result.exitCode, 0, reason: result.stderr);
    old = active();
    updater = from('$base/current');
    bundle(next, personal: false);
    pack();
  });
  tearDown(() => root.deleteSync(recursive: true));

  test(
    'cleanup protects pending, unowned, private and modified payloads',
    () async {
      final leaf = '1' * 64;
      final path = '$base/versions/$leaf';
      bundle(path, personal: false);
      write('$path/VERSION', 'Core 0.1.0-dev.7\nSource $_old\n');
      seal(path);
      await updater.cleanOldVersions(false);
      expect(Directory(path).existsSync(), isTrue);
      write(
        '$base/.managed-$leaf',
        sha256.convert(File('$path/SHA256SUMS').readAsBytesSync()).toString(),
      );
      await updater.cleanOldVersions(true);
      expect(Directory(path).existsSync(), isTrue);
      final marker = write('$path/user.cfg', 'keep');
      await updater.cleanOldVersions(false);
      expect(marker.readAsStringSync(), 'keep');
      marker.deleteSync();
      await stage();
      await updater.cleanOldVersions(false);
      expect(Directory(path).existsSync(), isTrue);
      Link('$base/pending').deleteSync();
      await updater.cleanOldVersions(false);
      expect(Directory(path).existsSync(), isFalse);
      expect(active(), old);
      expect(
        File('$base/current/offline/game.png').readAsStringSync(),
        'private icon',
      );
    },
  );

  test(
    'pending build becomes current only on first frame, keeping shortcuts, saves and private assets',
    () async {
      final save = write(
        '$home/.local/share/khonager-core/games/example/save',
        'saved',
      );
      final settings = write('$home/.config/core/prefs', 'prefs');
      final shortcut = File(
        '$home/.local/share/applications/dev.khonager.core.deck.desktop',
      );
      final before = shortcut.readAsStringSync();
      expect(await updater.currentSha(), _old);
      expect(await updater.pending(), isFalse);
      await stage();
      expect(await updater.pending(), isTrue);
      expect(active(), old);
      await expectLater(stage(), throwsStateError);
      final candidate = Link('$base/pending').targetSync();
      expect(File('$base/$candidate/install.sh').existsSync(), isFalse);
      // Use a standalone ELF. Renaming a multicall coreutils binary such
      // as cat to core_app can change its behavior. Grep signals that it
      // has actually launched. Keep it alive until we simulate a first frame.
      final signal = write('${root.path}/ready', '1\n');
      final pipe = '${root.path}/wait';
      expect(Process.runSync('mkfifo', [pipe]).exitCode, 0);
      final check = await Process.run('sha256sum', [
        '--quiet',
        '--strict',
        '-c',
        'SHA256SUMS',
      ], workingDirectory: '$base/$candidate');
      expect(
        check.exitCode,
        0,
        reason: 'Candidate integrity: ${check.stdout} ${check.stderr}',
      );
      final app = await Process.start(launch, [
        '--line-buffered',
        '-h',
        '1',
        signal.path,
        pipe,
      ], environment: environment);
      final errors = app.stderr.expand((e) => e).toList();
      final ready = await app.stdout
          .firstWhere((chunk) => chunk.isNotEmpty, orElse: () => <int>[])
          .timeout(const Duration(seconds: 10));
      expect(
        ready,
        '1\n'.codeUnits,
        reason: ready.isEmpty
            ? 'Launcher exited ${await app.exitCode}, current=${active()}, stderr=${String.fromCharCodes(await errors)}'
            : null,
      );
      expect(Link('$base/trial').targetSync(), candidate);
      await updater.markReady();
      expect(active(), old);
      final trial = from('$base/trial');
      expect(await trial.currentSha(), _new);
      await trial.markReady();
      expect(active(), candidate);
      expect(await trial.pending(), isFalse);
      File(pipe).writeAsStringSync('');
      expect(await app.exitCode, 0);
      expect(
        (await Process.run(launch, [
          '--version',
        ], environment: environment)).exitCode,
        0,
      );
      expect(await updater.currentSha(), isNull);
      expect(await from('$base/current').currentSha(), _new);
      expect(
        File(
          '$base/current/offline/Example-Linux-x86_64.tar.gz',
        ).readAsStringSync(),
        'archive',
      );
      expect(
        File('$base/current/offline/game.png').readAsStringSync(),
        'private icon',
      );
      expect(File('$base/$old/core_app').existsSync(), isTrue);
      expect(File('$home/untrusted').existsSync(), isFalse);
      expect(shortcut.readAsStringSync(), before);
      expect(save.readAsStringSync(), 'saved');
      expect(settings.readAsStringSync(), 'prefs');
    },
  );

  test(
    'failed native startup falls back on the same launch and the next',
    () async {
      await stage();
      for (var i = 0; i < 2; i++) {
        final result = await Process.run(launch, [
          'nomatch',
          '/dev/null',
        ], environment: environment);
        // The new grep exits 1 on an empty file. The prior app exits 0.
        expect(result.exitCode, 0, reason: result.stderr);
        expect(active(), old);
        expect(await updater.pending(), isFalse);
        expect(Link('$base/trial').existsSync(), isFalse);
      }
    },
  );

  test(
    'rechecks staged files before launch and never invokes a substituted script',
    () async {
      await stage();
      write('$base/pending/core_app', '#!/bin/sh\ntouch "$home/untrusted"\n');
      final result = await Process.run(launch, [], environment: environment);
      expect(result.exitCode, 0);
      expect(active(), old);
      expect(File('$home/untrusted').existsSync(), isFalse);
    },
  );

  test(
    'portable, missing profile and unknown source cannot self-update',
    () async {
      expect(await from(next).currentSha(), isNull);
      final marker = File('$base/self-update-v1')..deleteSync();
      expect(await updater.currentSha(), isNull);
      await expectLater(stage(), throwsStateError);
      write(marker.path, 'Installed by Core Deck\n');
      write('$base/current/VERSION', 'Core 0.1.0\nSource $_old-dirty\n');
      expect(await updater.currentSha(), isNull);
    },
  );

  test('rejects wrong size, digest, source, version and downgrade', () async {
    await expectLater(
      stage(size: archive.lengthSync() + 1),
      throwsFormatException,
    );
    await expectLater(
      stage(digest: 'sha256:${'a' * 64}'),
      throwsFormatException,
    );
    await expectLater(stage(sha: 'b' * 40), throwsFormatException);
    await expectLater(stage(version: '0.1.0-dev.10'), throwsFormatException);
    await expectLater(stage(version: '0.1.0-dev.7'), throwsFormatException);
    expect(active(), old);
    expect(await updater.pending(), isFalse);
  });

  test(
    'rejects traversal, links, offline injection, invalid binaries and incomplete packages',
    () async {
      pack(transform: 's|Core-Deck/core_app|Core-Deck/../escape|');
      await expectLater(stage(), throwsFormatException);
      final link = Link('$next/data/escape')..createSync('/tmp');
      pack();
      await expectLater(stage(), throwsFormatException);
      link.deleteSync();
      write('$next/offline/evil', 'untrusted');
      pack();
      await expectLater(stage(), throwsFormatException);
      Directory('$next/offline').deleteSync(recursive: true);
      write('$next/data/icudtl.dat', 'tampered');
      pack();
      await expectLater(stage(), throwsFormatException);
      write('$next/lib/libapp.so', 'not ELF');
      seal(next);
      pack();
      await expectLater(stage(), throwsFormatException);
      File('$next/lib/libapp.so').deleteSync();
      seal(next);
      pack();
      await expectLater(stage(), throwsFormatException);
      expect(active(), old);
      expect(await updater.pending(), isFalse);
      expect(Directory('$base/versions').listSync(), hasLength(1));
    },
  );
}
