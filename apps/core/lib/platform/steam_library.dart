import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show listEquals;

import '../domain/project.dart';
import 'linux_store.dart';
import 'steam_shortcuts.dart';
import 'steam_art.dart';
import 'steam_grid.dart';

class SteamLibrary {
  SteamLibrary({String? home, LinuxStore? store, bool Function()? busy})
    : home = home ?? Platform.environment['HOME'] ?? '',
      store = store ?? LinuxStore(),
      busy = busy ?? _steamOpen;

  final String home;
  final LinuxStore store;
  final bool Function() busy;
  static const preference = 'deck.steam.account';
  static const deferred =
      'Auto-add saved. In Desktop Mode exit Steam fully, open Core once, then start Steam to see new games.';
  static const failed =
      'Could not sync Steam shortcuts. Check the selected account and game files.';

  // Fail closed for Gaming Mode and for processes started by Steam itself.
  static bool _steamOpen() {
    if ([
      'SteamAppId',
      'SteamGameId',
      'STEAM_COMPAT_CLIENT_INSTALL_PATH',
      'STEAM_RUNTIME',
    ].any(Platform.environment.containsKey)) {
      return true;
    }
    for (final dir in Directory(
      '/proc',
    ).listSync(followLinks: false).whereType<Directory>()) {
      if (int.tryParse(dir.path.split('/').last) == null) continue;
      try {
        final name = File(
          '${dir.path}/comm',
        ).readAsStringSync().trim().toLowerCase();
        if (const {
          'steam',
          'steam.sh',
          'steamwebhelper',
          'gamescope',
          'steam-launcher',
          'steam-runtime-l',
        }.contains(name)) {
          return true;
        }
      } on FileSystemException {
        if (dir.existsSync()) return true;
      }
    }
    return false;
  }

  static FileSystemEntityType _type(String path) =>
      FileSystemEntity.typeSync(path, followLinks: false);
  String get _users => '$home/.local/share/Steam/userdata';
  List<String> accounts() {
    if (!home.startsWith('/') || !LinuxStore.supported) return [];
    final users = Directory(_users);
    if (!users.existsSync() || users.resolveSymbolicLinksSync() != _users) {
      return [];
    }
    final ids = <String>[];
    for (final dir
        in users.listSync(followLinks: false).whereType<Directory>()) {
      final account = dir.path.split('/').last;
      if (RegExp(r'^[1-9][0-9]{0,9}$').hasMatch(account) &&
          int.parse(account) <= 0xffffffff &&
          _type('${dir.path}/config') == FileSystemEntityType.directory) {
        ids.add(account);
      }
    }
    return ids..sort();
  }

  static const review = 'Review Elements of Survival in Steam';
  Future<Map<String, Project>> _verified(List<Project> projects) async {
    final entries = <String, Project>{};
    for (final project in projects) {
      final spec = project.linuxX64;
      if (spec == null) continue;
      final record = await store.localEntry(project.id);
      if (record == null) continue;
      final exe = project.linuxPath(spec['executable'], record['version']);
      final path = await store.verifiedShortcut(project.id, exe);
      if (path != null) entries[path] = project;
    }
    return entries;
  }

  Future<String> sync(String account, List<Project> projects) async {
    if (!accounts().contains(account)) {
      return 'Select a local Steam account to sync games.';
    }
    if (busy()) return deferred;
    final installed = await Isolate.run(() => _verified(projects));
    if (installed.isEmpty) {
      return 'Auto-add enabled. Install a game in Core first.';
    }
    final entries = <SteamGame>[
      for (final item in installed.entries)
        (name: item.value.name, launcher: item.key),
    ];
    final eos = installed.entries
        .where((e) => e.value.id == 'elemental')
        .firstOrNull
        ?.key;
    final config = '$_users/$account/config';
    if (!accounts().contains(account) || busy()) return deferred;
    final file = File('$config/shortcuts.vdf');
    final existed = _type(file.path) != FileSystemEntityType.notFound;
    Uint8List read() {
      if (!existed && _type(file.path) == FileSystemEntityType.notFound) {
        return SteamShortcuts.empty;
      }
      if (!existed ||
          _type(file.path) != FileSystemEntityType.file ||
          file.lengthSync() > SteamShortcuts.limit) {
        throw StateError(failed);
      }
      return file.readAsBytesSync();
    }

    final original = read();
    final grid = SteamGrid(config);
    final art = <int, Project>{};
    final protected = <int, bool>{};
    final updated = SteamShortcuts.append(
      original,
      entries,
      eosLauncher: eos,
      hasArt: (id) => protected[id] = grid.hasArt(id),
      icon: (path, id) {
        final project = installed[path]!;
        if (!SteamArt.supports(project.id)) return null;
        art[id] = project;
        if (grid.taken(id, '_icon')) return null;
        return grid.path(id, '_icon');
      },
    );
    final changed = !listEquals(original, updated.data);
    final pending = <int, List<String>>{};
    for (final id in art.keys) {
      final slots = SteamArt.sizes.keys
          .where((s) => !grid.taken(id, s))
          .toList();
      if (slots.isNotEmpty) pending[id] = slots;
    }
    String result(String status) =>
        updated.review ? '$review. $status' : status;
    if (!changed && pending.isEmpty) {
      return updated.review
          ? review
          : 'All installed Core games already have Steam shortcuts.';
    }
    final stage = Directory(config).createTempSync('.core-');
    final next = File('${stage.path}/new');
    final backup = File('${stage.path}/shortcuts.vdf.original');
    final pictures = <(int, String, File)>[];
    try {
      // Decode bundled art on Flutter's main isolate, and only for missing slots.
      for (final item in pending.entries) {
        final id = item.key, project = art[id]!;
        await SteamArt.render(
          project.id,
          project.id == 'elemental' ? SteamShortcuts.eos : project.name,
          item.value,
          (slot, png) {
            if (!accounts().contains(account) || busy()) {
              throw const _SteamStarted();
            }
            final target = File('${stage.path}/$id$slot.png');
            pictures.add((id, slot, target));
            target.writeAsBytesSync(png, flush: true);
          },
        );
      }
      if (!accounts().contains(account) || busy()) return deferred;
      if (changed) {
        next.writeAsBytesSync(updated.data, flush: true);
        if (existed) backup.writeAsBytesSync(original, flush: true);
        final mode = await Process.run('/usr/bin/chmod', [
          '600',
          '--',
          next.path,
          if (existed) backup.path,
        ]);
        if (mode.exitCode != 0) throw StateError(failed);
      }
      if (!accounts().contains(account) || !listEquals(read(), original)) {
        throw StateError(failed);
      }
      grid.refresh();
      if (protected.entries.any((e) => e.value != grid.hasArt(e.key))) {
        throw StateError(failed);
      }
      if (busy()) return deferred;
      if (changed) {
        if (existed) {
          if (!listEquals(read(), original)) throw StateError(failed);
          next.renameSync(file.path);
        } else {
          final link = Process.runSync('/usr/bin/ln', [
            '-T',
            '--',
            next.path,
            file.path,
          ]);
          if (link.exitCode != 0) throw StateError(failed);
        }
      }
      // A stop here is recoverable. The next sync fills just the missing art.
      for (final (id, slot, picture) in pictures) {
        if (!accounts().contains(account) || busy()) return deferred;
        grid.publish(id, slot, picture);
      }
      final status = [
        if (updated.added > 0)
          'Added ${updated.added} ${updated.added == 1 ? "game" : "games"}.',
        if (updated.renamed > 0) 'Updated the Elements of Survival title.',
        if (updated.archived > 0)
          'Archived the unused duplicate with a backup.',
        if (pictures.isNotEmpty) 'Synced Steam artwork.',
        'Start Steam to see the changes.',
      ].join(' ');
      return result(status);
    } on _SteamStarted {
      return deferred;
    } finally {
      if (accounts().contains(account) &&
          _type(stage.path) == FileSystemEntityType.directory) {
        for (final f in [next, ...pictures.map((p) => p.$3)]) {
          if (_type(f.path) == FileSystemEntityType.file) f.deleteSync();
        }
        if (!backup.existsSync() && stage.listSync().isEmpty) {
          stage.deleteSync();
        }
      }
    }
  }
}

class _SteamStarted implements Exception {
  const _SteamStarted();
}
