part of 'windows_games.dart';

// Only paths derived from the current catalog are ever opened. The ledger
// contains opaque inventory digests, never file paths to execute or delete.
class _ReleaseTree {
  _ReleaseTree(this.root);
  final Directory root;
  final List<File> files = [];
  final List<Directory> dirs = [];
  String scan({bool checkIdle = false}) {
    final rows = <String>[];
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
    require(files.isNotEmpty);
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
        await owner.installed(item) == version &&
            _ReleaseTree(dir).scan() == seal,
      );
      final owned = read()..[version] = seal;
      commit(owned);
      if (read()[version] != seal) return;
      final keep = owner.keepPrevious(item);
      for (final v in owner._versions(item).keys) {
        if (v == version || !owned.containsKey(v) || (keep && v == previous)) {
          continue;
        }
        if (owner._disposed || owner._transfer?.cancelled == true) return;
        final old = owner._release(item, v);
        if (_type(old.path) == FileSystemEntityType.notFound) continue;
        await owner._verify(old, item, v);
        if (_ReleaseTree(dir).scan() != seal || owner._disposed) return;
        remove({old: owned[v]!});
        owned.remove(v);
        commit(owned);
      }
    } catch (_) {
      // A missing drive, unknown receipt or changed tree vetoes deletion.
      // Failure to compact cannot invalidate the newly verified install.
      owner.cleanupDeferred = true;
    }
  }

  void remove(Map<Directory, String> selected) {
    final moved = <Directory, Directory>{};
    final trees = <_ReleaseTree, String>{};
    try {
      for (final e in selected.entries) {
        require(_ReleaseTree(e.key).scan(checkIdle: true) == e.value);
      }
      for (final e in selected.entries) {
        final trash = e.key.parent.createTempSync('.retired-');
        final dest = _under(trash.path, 'content');
        checkWindowsPath(dest, allowMissing: true);
        final detached = e.key.renameSync(dest);
        moved[e.key] = detached;
        final tree = _ReleaseTree(detached);
        require(tree.scan(checkIdle: true) == e.value);
        trees[tree] = e.value;
      }
    } catch (_) {
      for (final e in moved.entries.toList().reversed) {
        checkWindowsFolder(e.value);
        checkWindowsPath(e.key.path, allowMissing: true);
        require(_type(e.key.path) == FileSystemEntityType.notFound);
        e.value.renameSync(e.key.path);
      }
      rethrow;
    }
    for (final tree in trees.keys) {
      require(_ReleaseTree(tree.root).scan(checkIdle: true) == trees[tree]);
      for (final f in tree.files) {
        checkWindowsPath(f.path);
        f.deleteSync();
      }
      for (final d in tree.dirs.reversed) {
        checkWindowsFolder(d);
        d.deleteSync();
      }
      tree.root.parent.deleteSync();
    }
  }

  Future<void> uninstall(String expected) async {
    require(Platform.isWindows && await owner.installed(item) == expected);
    final owned = read();
    final selected = <Directory, String>{};
    for (final version in owner._versions(item).keys) {
      final dir = owner._release(item, version);
      if (_type(dir.path) == FileSystemEntityType.notFound) continue;
      if (!owned.containsKey(version)) {
        throw const WindowsMoveFailure(
          'Core cannot prove ownership of every version. Files kept.',
        );
      }
      await owner._verify(dir, item, version);
      selected[dir] = owned[version]!;
    }
    require(
      !owner._disposed &&
          selected.isNotEmpty &&
          await owner.installed(item) == expected,
    );
    remove(selected);
    require(await owner.installed(item) == null);
    commit({});
  }
}
