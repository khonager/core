import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';

import '../domain/project.dart';
import 'linux_archive.dart';
import 'linux_retention.dart';

const _mib = 1024 * 1024;
const _libraries = {
  'lib/libapp.so',
  'lib/libflutter_linux_gtk.so',
  'lib/libflutter_secure_storage_linux_plugin.so',
  'lib/liburl_launcher_linux_plugin.so',
  'lib/libdartjni.so',
};
const _required = {
  'VERSION',
  'SHA256SUMS',
  'core_app',
  'data/icudtl.dat',
  'data/flutter_assets/assets/catalog.json',
  ..._libraries,
};
final _dev = RegExp(
  r'^(?:0|[1-9]\d*)\.(?:0|[1-9]\d*)\.(?:0|[1-9]\d*)-dev\.[1-9]\d*$',
);
final _version = RegExp(r'^Core ([0-9A-Za-z.+-]+)\nSource ([0-9a-f]{40})\n$');

FileSystemEntityType _type(String path) =>
    FileSystemEntity.typeSync(path, followLinks: false);

/// Only the installer-owned profile participates. Portable builds and older
/// launchers have no startup handshake and must never switch themselves.
class LinuxSelfUpdate {
  LinuxSelfUpdate({String? home, String? executable})
    : _home = home ?? Platform.environment['HOME'] ?? '',
      _executable = executable ?? Platform.resolvedExecutable;

  final String _home, _executable;

  String get _base => '$_home/.local/share/khonager/core-deck';

  ({String path, String version, String sha})? _running(String link) {
    if (!Platform.isLinux || !_home.startsWith('/')) return null;
    try {
      final marker = File('$_base/self-update-v1');
      if (_type(_base) != FileSystemEntityType.directory ||
          _type('$_base/versions') != FileSystemEntityType.directory ||
          _type(marker.path) != FileSystemEntityType.file ||
          marker.lengthSync() > 64 ||
          marker.readAsStringSync() != 'Installed by Core Deck\n' ||
          _type('$_base/$link') != FileSystemEntityType.link) {
        return null;
      }
      final target = Link('$_base/$link').targetSync();
      final path = '$_base/$target';
      final info = File('$path/VERSION');
      if (!RegExp(r'^versions/[0-9a-f]{64}$').hasMatch(target) ||
          _type(path) != FileSystemEntityType.directory ||
          _type('$path/core_app') != FileSystemEntityType.file ||
          File('$path/core_app').resolveSymbolicLinksSync() != _executable ||
          _type(info.path) != FileSystemEntityType.file ||
          info.lengthSync() > 256) {
        return null;
      }
      final version = _version.firstMatch(info.readAsStringSync());
      if (version == null || version[2] == '0' * 40) return null;
      return (path: path, version: version[1]!, sha: version[2]!);
    } on FileSystemException {
      return null;
    } on FormatException {
      return null;
    }
  }

  Future<String?> currentVersion() async =>
      (_running('current') ?? _running('trial'))?.version;

  Future<String?> currentSha() async =>
      (_running('current') ?? _running('trial'))?.sha;

  Future<bool> pending() async =>
      _running('current') != null &&
      _type('$_base/pending') == FileSystemEntityType.link;

  /// The stable launcher keeps the previous version active until the new
  /// native app has actually rendered. A crash before this rename leaves the
  /// old executable, shortcut and settings intact, even on power loss.
  Future<void> markReady() async {
    if (_running('trial') != null) {
      await Link('$_base/trial').rename('$_base/current');
    }
  }

  // Previous public installers and their install.sh-stripped self-update
  // equivalents. Other historic versions without proof stay untouched.
  static const _known = {
    '56b773b9e3a1455f7c228225934927ad759e10494523392afb2a99d8aa3a007e',
    '27424f47ec0cc335baef592989c287d9faa97e281dd0cc6924a7f41ed105dff0',
    'e2ac8c2cc8667b476f5be6eccc75c4be2eb2e3c1373bf67fc6d75a03b560d255',
    'aab177667ea71a6dd58fd01eaf2b6346d67ed5550769d95ec6d29275aea301a8',
    '6edf3530dc3befac9766c271db525c03436df189c64103751a8c0e5919beda46',
    '32c00af12c1d55f64211d63cf60a2014122d5fa62c61f7f4ebfff0669cc92b3f',
    '9b9646eafb498f7011fff1b3dd7ad2e0b72915beb7fbb9b713adfc663f273e8a',
    '4dfe9aee1ee3c9c69f61a3a557a7097524af194a6e507a9f031511c36c516ec5',
    '636a093555c7a968f5678151f943b90f7cd1db964fdc16d04443538e3848ed8b',
    'fe8ad65da6506dc22bce40b6b0a81e3f8ee77407484b131b0315a716fb0d0551',
    '32384ea274a4eeccb5e06585748e86bfd2dbcedc7f07e0045989b2df7b769d30',
    '6a3da064ca4fc39c036a6fd1a406716a4ef037145f4475541e460c9f0df9bc38',
  };

  Future<void> cleanOldVersions(bool keepPrevious) async {
    try {
      final active = _running('current');
      if (active == null || !_dev.hasMatch(active.version)) return;
      bool safe() =>
          _running('current') == active &&
          _type('$_base/trial') == FileSystemEntityType.notFound &&
          _type('$_base/pending') == FileSystemEntityType.notFound;
      if (!safe()) return;
      final currentSums = File('${active.path}/SHA256SUMS');
      if (_type(currentSums.path) != FileSystemEntityType.file ||
          currentSums.lengthSync() > _mib) {
        return;
      }
      final missing = {..._required}..remove('SHA256SUMS');
      for (final line in currentSums.readAsLinesSync()) {
        if (line.length <= 68 || line.substring(64, 68) != '  ./') return;
        final relative = line.substring(68);
        checkGamePath(relative);
        missing.remove(relative);
        final target = File('${active.path}/$relative');
        if (target.resolveSymbolicLinksSync() != target.path ||
            line.substring(0, 64) !=
                (await sha256.bind(target.openRead()).single).toString()) {
          return;
        }
      }
      if (missing.isNotEmpty) return;
      final folder = Directory('$_base/versions');
      if (folder.resolveSymbolicLinksSync() != folder.path) return;
      final rows = <(Directory, String, Map<String, String>)>[];
      for (final dir in folder.listSync(followLinks: false)) {
        if (dir is! Directory || dir.path == active.path) continue;
        final leaf = dir.path.split('/').last;
        if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(leaf)) continue;
        final sums = File('${dir.path}/SHA256SUMS');
        if (_type(sums.path) != FileSystemEntityType.file ||
            sums.lengthSync() > _mib) {
          continue;
        }
        final bytes = sums.readAsBytesSync();
        final hash = sha256.convert(bytes).toString();
        final proof = File('$_base/.managed-$leaf');
        if (!_known.contains(hash) &&
            !(_type(proof.path) == FileSystemEntityType.file &&
                proof.lengthSync() == 64 &&
                proof.readAsStringSync() == hash)) {
          continue;
        }
        final info = File('${dir.path}/VERSION');
        if (_type(info.path) != FileSystemEntityType.file ||
            info.lengthSync() > 256) {
          continue;
        }
        final version = _version.firstMatch(info.readAsStringSync())?.group(1);
        if (version == null ||
            !_dev.hasMatch(version) ||
            (compareAvailableVersion(version, active.version) ?? 0) <= 0) {
          continue;
        }
        final files = <String, String>{};
        for (final line in const LineSplitter().convert(utf8.decode(bytes))) {
          if (line.length <= 68 || line.substring(64, 68) != '  ./') return;
          final name = line.substring(68);
          if (!_required.contains(name) &&
              name != 'install.sh' &&
              name != 'lib/native_assets.json' &&
              !name.startsWith('data/flutter_assets/')) {
            return;
          }
          files[name] = 'sha256:${line.substring(0, 64)}';
        }
        files['SHA256SUMS'] = 'sha256:$hash';
        if (files.keys.toSet().containsAll(_required)) {
          rows.add((dir, version, files));
        }
      }
      rows.sort((a, b) => compareAvailableVersion(a.$2, b.$2) ?? 0);
      for (final row in rows.skip(keepPrevious ? 1 : 0)) {
        if (!safe()) return;
        await retireVerified(row.$1, row.$3, safe);
      }
    } catch (_) {
      // Storage unavailable, unknown or busy. Never interfere with startup.
    }
  }

  Future<void> stage({
    required File archive,
    required String digest,
    required int size,
    required String sha,
    required String version,
  }) async {
    final active = _running('current');
    if (active == null || await pending()) {
      throw StateError('Install Core Deck first or finish its pending update.');
    }
    if (size <= 0 ||
        size > 128 * _mib ||
        !RegExp(r'^sha256:[0-9a-f]{64}$').hasMatch(digest) ||
        !RegExp(r'^[0-9a-f]{40}$').hasMatch(sha) ||
        sha == '0' * 40 ||
        sha == active.sha ||
        !_dev.hasMatch(version) ||
        version.length > 128 ||
        (_dev.hasMatch(active.version) &&
            (compareAvailableVersion(active.version, version) ?? 0) <= 0)) {
      throw const FormatException('Invalid or outdated Core update.');
    }
    final scratch = await Directory(_base).createTemp('.stage-');
    try {
      await Isolate.run(
        () => _unpack(archive, scratch, digest, size, sha, version),
      );
      final app = Directory('${scratch.path}/Core-Deck');
      await _preserveOffline(active.path, app.path);
      if (_running('current') != active) {
        throw StateError('Core changed while the update was being staged.');
      }
      // Unique even after a failed trial of the same archive. Never overwrite
      // an existing version, or replace a previously staged pending link.
      final id = sha256.convert(utf8.encode('$digest\n${scratch.path}'));
      final target = 'versions/$id';
      final staged = await app.rename('$_base/$target');
      try {
        final seal = File('$_base/.managed-$id');
        await seal.create(exclusive: true);
        await seal.writeAsString(
          sha256
              .convert(await File('${staged.path}/SHA256SUMS').readAsBytes())
              .toString(),
          flush: true,
        );
        await Link('$_base/pending').create(target);
      } catch (_) {
        await staged.delete(recursive: true);
        rethrow;
      }
    } finally {
      await scratch.delete(recursive: true);
    }
  }
}

Future<void> _preserveOffline(String oldPath, String newPath) async {
  final source = Directory('$oldPath/offline');
  if (_type(source.path) == FileSystemEntityType.notFound) return;
  if (_type(source.path) != FileSystemEntityType.directory) {
    throw const FormatException('Unsafe offline folder.');
  }
  final dest = await Directory('$newPath/offline').create();
  // The personal package stores immutable archives and icons here. Use hard
  // links on this same filesystem so each update doesn't duplicate gigabytes.
  await for (final entry in source.list(followLinks: false)) {
    if (entry is! File || _type(entry.path) != FileSystemEntityType.file) {
      throw const FormatException('Unsafe offline asset.');
    }
    final target = '${dest.path}/${entry.uri.pathSegments.last}';
    final linked = await Process.run('/usr/bin/ln', ['--', entry.path, target]);
    if (linked.exitCode != 0) await entry.copy(target);
  }
}

Future<void> _unpack(
  File archive,
  Directory scratch,
  String digest,
  int size,
  String sha,
  String version,
) async {
  var expanded = 0;
  const prefix = 'Core-Deck/';
  final hashes = await extractGame(
    archive: archive,
    target: scratch,
    files: {for (final name in _required) '$prefix$name'},
    size: size,
    digest: digest,
    cancelled: () => false,
    allowTarEntry: (path, directory, length) {
      expanded += length;
      if (expanded > 256 * _mib) return false;
      if (path == 'Core-Deck') return directory;
      if (!path.startsWith(prefix)) return false;
      final name = path.substring(prefix.length);
      if (directory) {
        return name == 'lib' || name == 'data' || name.startsWith('data/');
      }
      if (name == 'VERSION') return length <= 256;
      if (name == 'SHA256SUMS') return length <= _mib;
      return _required.contains(name) ||
          name == 'lib/native_assets.json' ||
          name == 'install.sh' ||
          name.startsWith('data/flutter_assets/');
    },
  );

  final dir = '${scratch.path}/Core-Deck';
  if (await File('$dir/VERSION').readAsString() !=
      'Core $version\nSource $sha\n') {
    throw const FormatException('Core release version or source mismatch.');
  }
  // Match the package script's sorted checksum inventory exactly. Never run
  // sha256sum against paths supplied by a downloaded manifest.
  hashes.remove('${prefix}SHA256SUMS');
  String inventory() => (hashes.keys.toList()..sort())
      .map(
        (path) =>
            '${hashes[path]!.substring(7)}  ./${path.substring(prefix.length)}\n',
      )
      .join();
  final sums = File('$dir/SHA256SUMS');
  if (await sums.readAsString() != inventory()) {
    throw const FormatException(
      'Incomplete Core release or checksum mismatch.',
    );
  }
  // Manual installation is the only way to install/replace the launcher.
  if (hashes.remove('${prefix}install.sh') != null) {
    await File('$dir/install.sh').delete();
    await sums.writeAsString(inventory(), flush: true);
  }
  for (final name in ['core_app', ..._libraries]) {
    final header = await File(
      '$dir/$name',
    ).openRead(0, 64).expand((b) => b).toList();
    if (header.length != 64 ||
        ascii.decode(header.take(4).toList()) != '\x7fELF' ||
        header[4] != 2 ||
        header[5] != 1 ||
        header[6] != 1 ||
        (header[16] != 3 && !(name == 'core_app' && header[16] == 2)) ||
        header[17] != 0 ||
        header[18] != 62 ||
        header[19] != 0) {
      throw const FormatException('Expected native Linux x86-64 Core files.');
    }
  }
  final mode = await Process.run('/usr/bin/chmod', [
    '700',
    '--',
    '$dir/core_app',
  ]);
  if (mode.exitCode != 0) throw StateError('Cannot enable Core executable.');
}
