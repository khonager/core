import 'dart:convert';
import 'dart:ffi' show Abi;
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../domain/project.dart' show compareAvailableVersion;
import '../domain/shadow_runtime.dart';
import 'linux_archive.dart';
import 'linux_retention.dart';

/// Each game has an exclusive lock shared by Core and desktop launches.
/// Only a single symlink changes when a verified release becomes current.
class LinuxStore {
  LinuxStore({String? dataHome, this.keepPrevious})
    : _data = dataHome ?? _defaultHome();

  final String _data;
  final bool Function()? keepPrevious;
  static bool get supported =>
      Platform.isLinux && Abi.current() == Abi.linuxX64;

  static String _defaultHome() {
    final xdg = Platform.environment['XDG_DATA_HOME'];
    if (xdg != null && xdg.startsWith('/')) return xdg;
    final home = Platform.environment['HOME'];
    if (home == null || !home.startsWith('/')) {
      throw StateError('No Linux home directory was found.');
    }
    return '$home/.local/share';
  }

  static FileSystemEntityType _kind(String path) =>
      FileSystemEntity.typeSync(path, followLinks: false);

  static Directory _directory(String path) {
    if (_kind(path) == FileSystemEntityType.notFound) {
      Directory(path).createSync();
    }
    if (_kind(path) != FileSystemEntityType.directory) {
      throw StateError('Unsafe Core storage path.');
    }
    return Directory(path);
  }

  Directory _root(String id) {
    if (!supported ||
        !_data.startsWith('/') ||
        RegExp(r'[\x00-\x1f]').hasMatch(_data) ||
        !RegExp(r'^[a-z0-9][a-z0-9_-]{0,63}$').hasMatch(id)) {
      throw ArgumentError(
        'Expected a Linux x86-64 game and a safe project ID.',
      );
    }
    Directory(_data).createSync(recursive: true);
    final root = _directory('$_data/khonager-core');
    final games = _directory('${root.path}/games');
    return _directory('${games.path}/$id');
  }

  File _desktop(String id) {
    final apps = _directory('$_data/applications');
    return File('${apps.path}/khonager-core-$id.desktop');
  }

  static String _desktopText(String name, Directory root) {
    if (name.trim().isEmpty || RegExp(r'[\x00-\x1f\\]').hasMatch(name)) {
      throw const FormatException('Invalid game title.');
    }
    final path = '${root.path}/current/launch'
        .replaceAllMapped(RegExp(r'["\x60$\\]'), (m) => '\\${m[0]}')
        .replaceAll('\\', '\\\\')
        .replaceAll('%', '%%');
    return '[Desktop Entry]\nType=Application\nName=$name\nExec="$path"\n'
        'Terminal=false\nCategories=Game;\n';
  }

  static Future<void> _executable(String file) async {
    final result = await Process.run('/usr/bin/chmod', ['700', '--', file]);
    if (result.exitCode != 0) throw StateError('Unable to enable launching.');
  }

  static const _busy = 73;
  static List<String> _lock(Directory root) => [
    '-n',
    '-E',
    '$_busy',
    '--',
    root.path,
  ];

  Future<bool> running(String id) async {
    final result = await Process.run('/usr/bin/flock', [
      ..._lock(_root(id)),
      '/usr/bin/true',
    ]);
    if (result.exitCode == _busy) return true;
    if (result.exitCode != 0) throw StateError('Unable to check game status.');
    return false;
  }

  // flock locks the game directory itself, so no stale lockfile survives a
  // crash. Closing stdin releases the lock even if Core is interrupted.
  static Future<void> _exclusive(
    Directory root,
    Future<void> Function() work,
  ) async {
    final lock = await Process.start('/usr/bin/flock', [
      ..._lock(root),
      '/bin/sh',
      '-c',
      'echo ready; read -r done',
    ]);
    final noHandshake = await lock.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .isEmpty;
    if (noHandshake) {
      await lock.exitCode;
      throw StateError('Close the game and any other operation first.');
    }
    try {
      await work();
    } finally {
      await lock.stdin.close();
      await lock.exitCode;
    }
  }

  static Directory? _active(Directory root) {
    final path = '${root.path}/current';
    if (_kind(path) == FileSystemEntityType.notFound) return null;
    final target = Link(path).targetSync();
    final dir = Directory('${root.path}/$target');
    if (!RegExp(r'^release-[A-Za-z0-9]+$').hasMatch(target) ||
        _kind(dir.path) != FileSystemEntityType.directory) {
      throw StateError('Invalid active game folder.');
    }
    return dir;
  }

  static File _file(Directory dir, String relative) {
    checkGamePath(relative);
    var path = dir.path;
    final parts = relative.split('/');
    for (final name in parts.take(parts.length - 1)) {
      path = '$path/$name';
      if (_kind(path) != FileSystemEntityType.directory) {
        throw StateError('Unsafe installed game directory.');
      }
    }
    final file = File('$path/${parts.last}');
    if (_kind(file.path) != FileSystemEntityType.file) {
      throw StateError('Missing or unsafe installed game file.');
    }
    return file;
  }

  static Future<Map<String, dynamic>> _receipt(Directory dir) async {
    final record = _file(dir, 'receipt.json');
    if (await record.length() > 2 * 1024 * 1024) {
      throw const FormatException('Invalid game installation record.');
    }
    final data =
        jsonDecode(await record.readAsString()) as Map<String, dynamic>;
    final files = data['files'] as Map<String, dynamic>;
    final source = data['sha'];
    if (!files.containsKey(data['executable']) ||
        data['format'] != 1 ||
        data['dev'] is! bool ||
        data['version'] is! String ||
        data['digest'] is! String ||
        !RegExp(r'^sha256:[0-9a-f]{64}$').hasMatch(data['digest']) ||
        (source != null &&
            (source is! String ||
                !RegExp(r'^[0-9a-f]{40}$').hasMatch(source)))) {
      throw const FormatException('Invalid game installation record.');
    }
    if (ShadowRuntime.knownArchive(data['digest'])) {
      ShadowRuntime.verify(
        'shadow-strike-arena',
        data['version'],
        data['digest'],
        files.cast<String, String>(),
        entryPoint: data['executable'],
      );
    }
    return data;
  }

  static Future<bool> _matches(File file, String hash) async =>
      'sha256:${await sha256.bind(file.openRead()).single}' == hash;

  // Fast local inventory for the Play button only. Never use this as
  // proof of installed bytes for a launch, transfer or patch.
  Future<Map<String, dynamic>?> localEntry(String id) async {
    final active = _active(_root(id));
    if (active == null) return null;
    final data = await _receipt(active);
    for (final path in (data['files'] as Map).keys) {
      _file(active, 'files/$path');
    }
    await _validateBinary(_file(active, 'files/${data['executable']}'));
    return data;
  }

  Future<Map<String, dynamic>?> installed(String id) async {
    final active = _active(_root(id));
    if (active == null) return null;
    return _verified(active);
  }

  static Future<Map<String, dynamic>> _verified(Directory active) async {
    final data = await _receipt(active);
    for (final entry in (data['files'] as Map<String, dynamic>).entries) {
      if (!await _matches(
        _file(active, 'files/${entry.key}'),
        entry.value as String,
      )) {
        throw StateError('Installed game files changed. Reinstall to repair.');
      }
    }
    return data;
  }

  // A verified full EOS archive supplies every byte of the next install.
  // Only damage to the existing pack may be tolerated, never a redirected
  // file, a changed runner or an unrecognized installation inventory.
  static Future<bool> _damagedPack(
    Directory previous,
    Map<String, dynamic> receipt,
    String runnerDigest,
  ) async {
    final version = receipt['version'] as String;
    final label = version.endsWith('.0')
        ? version.substring(0, version.length - 2)
        : version;
    final folder = 'Elemental-Crossing-v$label-Linux';
    final files = receipt['files'] as Map<String, dynamic>;
    final names = {...EosDelta.kept, 'elemental.pck', 'ELEMENTAL-LAB.md'};
    if (receipt['executable'] != '$folder/elemental' ||
        files['$folder/elemental'] != runnerDigest ||
        files.length != names.length) {
      throw StateError('Unrecognized game installation.');
    }
    var damaged = false;
    for (final name in names) {
      final path = '$folder/$name';
      final hash = files[path];
      if (hash is! String || !RegExp(r'^sha256:[0-9a-f]{64}$').hasMatch(hash)) {
        throw StateError('Invalid installed file record.');
      }
      if (!await _matches(_file(previous, 'files/$path'), hash)) {
        if (name != 'elemental.pck') {
          throw StateError('Installed files changed beyond the game pack.');
        }
        damaged = true;
      }
    }
    return damaged;
  }

  static Future<void> _validateBinary(File binary) async {
    final handle = await binary.open();
    try {
      final header = ByteData.sublistView(await handle.read(64));
      if (header.lengthInBytes != 64 ||
          header.getUint32(0) != 0x7f454c46 ||
          header.getUint8(4) != 2 ||
          header.getUint8(5) != 1 ||
          header.getUint8(6) != 1 ||
          !const {2, 3}.contains(header.getUint16(16, Endian.little)) ||
          header.getUint16(18, Endian.little) != 62 ||
          header.getUint16(52, Endian.little) != 64 ||
          header.getUint16(56, Endian.little) == 0) {
        throw const FormatException(
          'Expected a native Linux x86-64 executable.',
        );
      }
    } finally {
      await handle.close();
    }
  }

  static List<String> _launchArgs(Directory root, String executable) {
    checkGamePath(executable);
    final parts = executable.split('/');
    final name = parts.removeLast();
    return [
      ..._lock(root),
      '/usr/bin/env',
      '-C',
      '${root.path}/current/files/${parts.join('/')}',
      './$name',
    ];
  }

  static String _launcher(Directory root, String executable) {
    final args = _launchArgs(
      root,
      executable,
    ).map((s) => "'${s.replaceAll("'", "'\\''")}'").join(' ');
    return '#!/bin/sh\nexec /usr/bin/flock $args\n';
  }

  Future<String?> verifiedShortcut(String id, String executable) async {
    final root = _root(id);
    final active = _active(root);
    if (active == null) return null;
    final file = _file(active, 'launch');
    if (await file.length() > 8192 ||
        await file.readAsString() != _launcher(root, executable) ||
        (await file.stat()).mode & 64 == 0 ||
        (await _verified(active))['executable'] != executable ||
        _active(root)?.path != active.path) {
      throw StateError('Unverified game shortcut.');
    }
    return '${root.path}/current/launch';
  }

  Future<int> launch(String id, String executable) async {
    final root = _root(id);
    final active = _active(root);
    if (active == null ||
        (await Isolate.run(() => _verified(active)))['executable'] !=
            executable ||
        _active(root)?.path != active.path) {
      throw StateError('Game is missing or the catalog entry changed.');
    }
    await _validateBinary(_file(active, 'files/$executable'));
    final game = await Process.start(
      '/usr/bin/flock',
      _launchArgs(root, executable),
    );
    await game.stdin.close();
    await Future.wait([game.stdout.drain<void>(), game.stderr.drain<void>()]);
    return game.exitCode;
  }

  Future<void> install({
    required String id,
    required String name,
    required String executable,
    required List<String> requiredFiles,
    required File archive,
    LinuxDelta? delta,
    String? runnerDigest,
    String? expectedBaseDigest,
    required String digest,
    required int size,
    required String version,
    required bool dev,
    required String? sha,
    required bool Function() cancelled,
    bool requireEmpty = false,
    bool repairDevelopment = false,
    ({String version, String digest})? expectedDevelopment,
  }) async {
    final root = _root(id);
    final paths = {
      executable,
      ...ShadowRuntime.requiredFiles(id, version, digest, requiredFiles),
    };
    paths.forEach(checkGamePath);
    if (version.trim().isEmpty ||
        (sha != null && !RegExp(r'^[0-9a-f]{40}$').hasMatch(sha))) {
      throw const FormatException('Invalid game version or source.');
    }
    final desktopText = _desktopText(name, root);
    if (repairDevelopment &&
        (id != 'elemental' ||
            !dev ||
            delta != null ||
            runnerDigest == null ||
            expectedDevelopment == null ||
            expectedDevelopment.digest != expectedBaseDigest ||
            compareAvailableVersion(expectedDevelopment.version, version) !=
                1)) {
      throw StateError('Expected a verified full Development upgrade.');
    }
    await _exclusive(root, () async {
      final previous = _active(root);
      if (requireEmpty && previous != null) {
        throw StateError('Already installed');
      }
      // A fallback download may outlive the base that was reviewed.
      if (expectedBaseDigest != null &&
          (previous == null ||
              (await _receipt(previous))['digest'] != expectedBaseDigest)) {
        throw StateError('Installed game changed during transfer.');
      }
      Map<String, dynamic>? deltaReceipt;
      if (delta != null) {
        if (id != delta.projectId ||
            dev != delta.development ||
            previous == null ||
            delta.targetVersion != version) {
          throw StateError('Invalid game update');
        }
        deltaReceipt = await _receipt(previous);
        if (deltaReceipt['version'] != delta.baseVersion ||
            deltaReceipt['dev'] != dev ||
            (delta is! FileDelta && expectedDevelopment == null) ||
            (delta is FileDelta && delta.archiveDigest != digest)) {
          throw StateError('Game changed since review.');
        }
      }
      Map<String, dynamic>? repairReceipt;
      var retainPrevious = false;
      if (expectedDevelopment != null) {
        final before = previous == null
            ? null
            : repairDevelopment
            ? await _receipt(previous)
            : deltaReceipt ?? await _verified(previous);
        if (before == null ||
            before['dev'] != true ||
            before['version'] != expectedDevelopment.version ||
            before['digest'] != expectedDevelopment.digest ||
            !dev ||
            cancelled()) {
          throw StateError('Installed version changed since review.');
        }
        if (repairDevelopment) {
          repairReceipt = before;
          retainPrevious = await _damagedPack(previous!, before, runnerDigest!);
        }
      }
      final desktop = _desktop(id);
      final stage = await root.createTemp('release-');
      final target = stage.path.split('/').last;
      final link = Link('${root.path}/.next-$target');
      var created = false;
      File? renamedShortcut;
      try {
        final files = delta != null
            ? await delta.stage(
                patch: archive,
                target: Directory('${stage.path}/files'),
                source: (path) => _file(previous!, 'files/$path'),
                receipt: deltaReceipt!,
                executable: executable,
                cancelled: cancelled,
              )
            : await extractGame(
                archive: archive,
                target: Directory('${stage.path}/files'),
                files: paths,
                size: size,
                digest: digest,
                cancelled: cancelled,
              );
        if (!files.keys.toSet().containsAll(paths)) {
          throw const FormatException('Incomplete game');
        }
        ShadowRuntime.verify(
          id,
          version,
          digest,
          files,
          entryPoint: executable,
        );
        if (runnerDigest != null && files[executable] != runnerDigest) {
          throw const FormatException('Unrecognized game runner.');
        }
        final binary = _file(stage, 'files/$executable');
        await _validateBinary(binary);
        for (final path in requiredFiles.where((p) => p.endsWith('.pck'))) {
          if (ascii.decode(
                await _file(
                  stage,
                  'files/$path',
                ).openRead(0, 4).expand((b) => b).toList(),
              ) !=
              'GDPC') {
            throw const FormatException('Invalid Godot game pack.');
          }
        }
        await _executable(binary.path);
        final launcher = File('${stage.path}/launch');
        await launcher.writeAsString(_launcher(root, executable), flush: true);
        await _executable(launcher.path);
        await File('${stage.path}/receipt.json').writeAsString(
          jsonEncode({
            'format': 1,
            'name': name,
            'version': version,
            'digest': digest,
            'sha': sha,
            'dev': dev,
            'executable': executable,
            'files': files,
          }),
          flush: true,
        );
        await link.create(target);
        if (_kind(desktop.path) == FileSystemEntityType.notFound) {
          await desktop.create(exclusive: true);
          created = true;
          await desktop.writeAsString(desktopText, flush: true);
        } else {
          if (_kind(desktop.path) != FileSystemEntityType.file) {
            throw StateError('A different desktop shortcut already exists.');
          }
          final existing = await desktop.readAsString();
          if (existing != desktopText) {
            // Only migrate an unmodified shortcut owned by the current receipt.
            if (previous == null ||
                existing !=
                    _desktopText(
                      (await _receipt(previous))['name'] as String,
                      root,
                    )) {
              throw StateError('A different desktop shortcut already exists.');
            }
            renamedShortcut = File('${stage.path}/next.desktop');
            await renamedShortcut.writeAsString(desktopText, flush: true);
          }
        }
        if (repairReceipt != null &&
            (_active(root)?.path != previous!.path ||
                jsonEncode(await _receipt(previous)) !=
                    jsonEncode(repairReceipt))) {
          throw StateError('Installed game changed during repair.');
        }
        if (cancelled()) throw StateError('Installation cancelled.');
        await renamedShortcut?.rename(desktop.path);
        await link.rename('${root.path}/current');
      } catch (_) {
        if (created) await desktop.delete();
        if (await link.exists()) await link.delete();
        await stage.delete(recursive: true);
        rethrow;
      }
      // Only retire verified Core payloads after the atomic switch. A failed
      // cleanup must never change the outcome of an already committed update.
      try {
        if (_active(root)?.path != stage.path || retainPrevious) return;
        final active = await _verified(stage);
        final keep = keepPrevious?.call() ?? false;
        for (final dir in root.listSync(followLinks: false)) {
          if (dir is! Directory ||
              dir.path == stage.path ||
              !RegExp(r'^release-[A-Za-z0-9]+$').hasMatch(
                dir.uri.pathSegments.where((s) => s.isNotEmpty).last,
              ) ||
              (keep && dir.path == previous?.path)) {
            continue;
          }
          try {
            final old = await _receipt(dir);
            if (old['name'] != active['name'] ||
                old['executable'] != active['executable']) {
              continue;
            }
            if (dir.path != previous?.path &&
                (compareAvailableVersion(old['version'], active['version']) ??
                        0) <=
                    0) {
              continue;
            }
            final raw = _file(dir, 'receipt.json').readAsBytesSync();
            if (jsonEncode(jsonDecode(utf8.decode(raw))) != jsonEncode(old)) {
              continue;
            }
            await retireVerified(dir, {
              for (final e in (old['files'] as Map).entries)
                'files/${e.key}': e.value as String,
              'launch':
                  'sha256:${sha256.convert(utf8.encode(_launcher(root, old['executable'])))}',
              'receipt.json': 'sha256:${sha256.convert(raw)}',
            }, () => _active(root)?.path == stage.path);
          } catch (_) {
            // Preserve any unrecognized or busy folder.
          }
        }
      } catch (_) {
        // Retry on a later successful update.
      }
    });
  }

  Future<void> uninstall(String id) async {
    final root = _root(id);
    await _exclusive(root, () async {
      final active = _active(root);
      if (active == null) return;
      final data = await _receipt(active);
      final desktop = _desktop(id);
      if (_kind(desktop.path) == FileSystemEntityType.file &&
          await desktop.readAsString() ==
              _desktopText(data['name'] as String, root)) {
        await desktop.delete();
      }
      await Link('${root.path}/current').delete();
      await _retire(active);
    });
  }

  // Only remove known, unmodified payloads. Never descend recursively into
  // an installed directory: the game may have written saves alongside it.
  static Future<void> _retire(Directory dir) async {
    try {
      final data = await _receipt(dir);
      final parents = <String>{};
      for (final file in (data['files'] as Map<String, dynamic>).entries) {
        final item = _file(dir, 'files/${file.key}');
        if (await _matches(item, file.value as String)) await item.delete();
        var parent = item.parent;
        while (parent.path != dir.path) {
          parents.add(parent.path);
          parent = parent.parent;
        }
      }
      for (final path
          in parents.toList()..sort((a, b) => b.length.compareTo(a.length))) {
        final folder = Directory(path);
        if (await folder.list().isEmpty) await folder.delete();
      }
      await _file(dir, 'launch').delete();
      await _file(dir, 'receipt.json').delete();
      if (await dir.list().isEmpty) await dir.delete();
    } catch (_) {
      // Failed cleanup must never roll back a committed switch or delete
      // an unknown directory. Leave the old version in place for recovery.
    }
  }
}
