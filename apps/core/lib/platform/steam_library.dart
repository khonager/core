import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show listEquals;
import '../domain/project.dart';
import 'linux_store.dart';
import 'steam_shortcuts.dart';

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

  Future<String> sync(String account, List<Project> projects) =>
      Isolate.run(() => _sync(account, projects));

  Future<String> _sync(String account, List<Project> projects) async {
    if (!accounts().contains(account)) {
      return 'Select a local Steam account to sync games.';
    }
    if (busy()) return deferred;
    final entries = <SteamGame>[];
    for (final project in projects) {
      final spec = project.linuxX64;
      if (spec == null) continue;
      final record = await store.localEntry(project.id);
      if (record == null) continue;
      final exe = project.linuxPath(spec['executable'], record['version']);
      final path = await store.verifiedShortcut(project.id, exe);
      if (path != null) entries.add((name: project.name, launcher: path));
    }
    if (entries.isEmpty) {
      return 'Auto-add enabled. Install a game in Core first.';
    }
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
    final updated = SteamShortcuts.append(original, entries);
    if (updated.added == 0) {
      return 'All installed Core games already have Steam shortcuts.';
    }
    final stage = Directory(config).createTempSync('.core-');
    final next = File('${stage.path}/new');
    final backup = File('${stage.path}/shortcuts.vdf.original');
    try {
      next.writeAsBytesSync(updated.data, flush: true);
      if (existed) backup.writeAsBytesSync(original, flush: true);
      final mode = await Process.run('/usr/bin/chmod', [
        '600',
        '--',
        next.path,
      ]);
      if (mode.exitCode != 0) throw StateError(failed);
      if (!accounts().contains(account) || !listEquals(read(), original)) {
        throw StateError(failed);
      }
      if (busy()) return deferred;
      // Refuse a newly created file. A same-directory rename commits an
      // existing list atomically after the last client and content check.
      if (existed) {
        if (!listEquals(read(), original)) throw StateError(failed);
        next.renameSync(file.path);
      } else {
        final link = Process.runSync('/usr/bin/ln', [
          '--',
          next.path,
          file.path,
        ]);
        if (link.exitCode != 0) throw StateError(failed);
      }
      final noun = updated.added == 1 ? 'game' : 'games';
      return 'Added ${updated.added} $noun. Start Steam to see them in Non-Steam.';
    } finally {
      if (next.existsSync()) next.deleteSync();
      if (!backup.existsSync()) stage.deleteSync();
    }
  }
}
