part of 'windows_games.dart';

// Only paths derived from the current catalog are ever opened. The ledger
// contains opaque inventory digests, never file paths to execute or delete.
class _ReleaseTree {
  _ReleaseTree(this.root);
  final Directory root;
  final List<File> files = [];
  final List<Directory> dirs = [];
  final rows = <String>[];
  String scan({bool checkIdle = false, bool partial = false}) {
    void walk(Directory dir) {
      checkWindowsFolder(dir);
      dirs.add(dir);
      rows.add(
        jsonEncode([
          dir.path.substring(root.path.length),
          windowsObjectId(dir),
        ]),
      );
      for (final child in dir.listSync(followLinks: false)) {
        checkWindowsPath(child.path);
        if (child is Directory) {
          walk(child);
          continue;
        }
        if (child is! File) throw const FormatException();
        if (checkIdle && !windowsExecutableIdle(child)) throw _closeFirst;
        final stat = child.statSync();
        rows.add(
          jsonEncode([
            child.path.substring(root.path.length),
            windowsObjectId(child),
            stat.size,
            stat.modified.microsecondsSinceEpoch,
          ]),
        );
        files.add(child);
      }
    }

    walk(root);
    require(partial || files.isNotEmpty);
    return sha256.convert(utf8.encode(jsonEncode(rows..sort()))).toString();
  }
}

class _Retention {
  _Retention(this.owner, this.item);
  final WindowsGames owner;
  final Item item;
  File get ledger =>
      File(_under(owner._base.path, '.owned-${item.name}-v1.json'));
  Map<String, String> read() {
    final f = ledger;
    checkWindowsPath(f.path, allowMissing: true);
    if (_type(f.path) == FileSystemEntityType.notFound) return {};
    require(f.lengthSync() < 65536);
    final data = jsonDecode(f.readAsStringSync()) as Map;
    final entries = Map<String, String>.from(data['owned'] as Map);
    require(
      data['item'] == item.name &&
          data['hash'] ==
              sha256.convert(utf8.encode(jsonEncode(entries))).toString(),
    );
    return entries;
  }

  void commit(Map<String, String> owned) {
    final f = ledger;
    checkWindowsPath(f.path, allowMissing: true);
    final scratch = owner._base.createTempSync('.register-');
    final tmp = File(_under(scratch.path, 'record'));
    try {
      tmp.writeAsStringSync(
        jsonEncode({
          'item': item.name,
          'owned': owned,
          'hash': sha256.convert(utf8.encode(jsonEncode(owned))).toString(),
        }),
        flush: true,
      );
      tmp.renameSync(f.path);
    } finally {
      try {
        scratch.deleteSync();
      } on FileSystemException {
        /* keep failed transaction */
      }
    }
  }

  Future<void> register(String version, String? previous, String? seal) async {
    if (!Platform.isWindows || seal == null) return;
    try {
      final dir = owner._release(item, version);
      require(
        await owner._verifiedVersion(item) == version &&
            _ReleaseTree(dir).scan() == seal,
      );
      final owned = read()..[version] = seal;
      commit(owned);
      if (read()[version] != seal) return;
      final keep = owner.keepPrevious(item);
      if (previous != null && !owned.containsKey(previous)) {
        owner.cleanupDeferred = true;
      }
      for (final v in owner._versions(item).keys) {
        if (v == version || !owned.containsKey(v) || (keep && v == previous)) {
          continue;
        }
        if (owner._disposed || owner._transfer?.cancelled == true) return;
        final old = owner._release(item, v);
        if (_type(old.path) == FileSystemEntityType.notFound) continue;
        await owner._verify(old, item, v);
        if (_ReleaseTree(dir).scan() != seal || owner._disposed) return;
        final txn = _WindowsCleanup(owner, item);
        txn.begin({v: owned[v]!}, active: version);
        await txn.recover();
        owned.remove(v);
        commit(owned);
      }
    } catch (_) {
      // A missing drive, unknown receipt or changed tree vetoes deletion.
      // Failure to compact cannot invalidate the newly verified install.
      owner.cleanupDeferred = true;
    }
  }

  Future<void> uninstall(String expected) async {
    require(
      Platform.isWindows && await owner._verifiedVersion(item) == expected,
    );
    final owned = read();
    final selected = <Directory, String>{};
    for (final version in owner._versions(item).keys) {
      final dir = owner._release(item, version);
      if (_type(dir.path) == FileSystemEntityType.notFound) continue;
      if (!owned.containsKey(version)) {
        throw const WindowsMoveFailure(
          'Files kept. Some versions predate Core ownership records. Choose Open installation folder and inspect the parent folder before managing older copies manually.',
        );
      }
      await owner._verify(dir, item, version);
      selected[dir] = owned[version]!;
    }
    require(
      !owner._disposed &&
          selected.isNotEmpty &&
          await owner._verifiedVersion(item) == expected,
    );
    final txn = _WindowsCleanup(owner, item);
    txn.begin({
      for (final v in owner._versions(item).keys)
        if (selected.keys.any((d) => d.path == owner._release(item, v).path))
          v: owned[v]!,
    });
    await txn.recover();
    require(await owner._verifiedVersion(item) == null);
    commit({});
  }
}
