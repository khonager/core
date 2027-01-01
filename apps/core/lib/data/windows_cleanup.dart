part of 'windows_games.dart';

/// A single transaction per title, always under the library operations lock.
/// Never follow a journal path to a member. Enumerate the live tree, require
/// each surviving member to match the original, then delete by verified handle.
class _WindowsCleanup {
  _WindowsCleanup(this.owner, this.item);
  final WindowsGames owner;
  final Item item;
  _WindowsLocations get locations => owner._locations;
  _Retention get receipts => _Retention(owner, item);
  File get log => File(_under(owner._base.path, '.cleanup-${item.name}.json'));
  bool get pending {
    checkWindowsPath(log.path, allowMissing: true);
    return _type(log.path) != FileSystemEntityType.notFound;
  }

  void write(Map<String, dynamic> body) {
    final tmp = owner._base.createTempSync('.txn-');
    final record = File(_under(tmp.path, 'record'));
    final bytes = utf8.encode(jsonEncode(body));
    require(bytes.length <= 4194304);
    record.writeAsStringSync(
      jsonEncode({'body': body, 'hash': sha256.convert(bytes).toString()}),
      flush: true,
    );
    checkWindowsPath(log.path, allowMissing: true);
    record.renameSync(log.path);
    try {
      tmp.deleteSync();
    } on FileSystemException {
      /* empty scratch */
    }
  }

  void activation(Directory root, String version, String seal) {
    require(!pending);
    write({
      'phase': 'install',
      'root': windowsObjectId(root),
      'version': version,
      'seal': seal,
    });
    owner.interruption?.call('intent');
  }

  Directory folder(Directory root, String v, {bool hidden = false}) {
    require(owner._versions(item).containsKey(v));
    return Directory(
      _under(root.path, "${hidden ? '.retired-' : ''}${_titles[item]}-$v"),
    );
  }

  bool exists(Directory dir) {
    checkWindowsPath(dir.path, allowMissing: true);
    return _type(dir.path) != FileSystemEntityType.notFound;
  }

  void begin(
    Map<String, String> selected, {
    String? active,
    Directory? destination,
    Map<String, String>? next,
  }) {
    require(!pending && (selected.isNotEmpty || destination != null));
    final source = locations.root(item);
    final owned = receipts.read();
    final trees = <String, List<String>>{};
    for (final v in selected.keys) {
      final tree = _ReleaseTree(folder(source, v));
      require(
        !exists(folder(source, v, hidden: true)) &&
            owned[v] == selected[v] &&
            tree.scan(checkIdle: true) == owned[v],
      );
      trees[v] = tree.rows;
    }
    final record = <String, dynamic>{
      'phase': destination == null ? 'prepare' : 'move',
      'root': windowsObjectId(source),
      'path': source.path,
      'active': active,
      'owned': owned,
      'trees': trees,
      if (destination != null) 'to': windowsObjectId(destination),
      'next': ?next,
    };
    write(record);
    owner.interruption?.call('prepared');
    if (destination != null) return;
    for (final v in selected.keys) {
      final target = folder(source, v, hidden: true);
      require(!exists(target));
      folder(source, v).renameSync(target.path);
      owner.interruption?.call('detached');
      require(_ReleaseTree(target).scan(checkIdle: true) == owned[v]);
    }
    if (active != null) {
      require(_ReleaseTree(folder(source, active)).scan() == owned[active]);
    }
    write(record..['phase'] = 'commit');
    owner.interruption?.call('committed');
  }

  Future<void> recover() async {
    if (!pending) return;
    require(log.lengthSync() <= 4200000);
    final doc = jsonDecode(log.readAsStringSync()) as Map;
    final body = doc['body'] as Map;
    require(
      sha256.convert(utf8.encode(jsonEncode(body))).toString() == doc['hash'],
    );
    final root = locations.root(item);
    final rid = windowsObjectId(root);
    final phase = body['phase'];
    final owned = receipts.read();
    if (phase == 'install') {
      final v = body['version'] as String;
      if (rid == body['root'] && exists(folder(root, v))) {
        require(
          await owner._verifiedVersion(item) == v &&
              _ReleaseTree(folder(root, v)).scan() == body['seal'],
        );
        receipts.commit(owned..[v] = body['seal'] as String);
      }
      finish();
      return;
    }
    require(const {'prepare', 'commit', 'move'}.contains(phase));
    final moving = phase == 'move';
    if (moving && rid == body['root']) {
      finish();
      return;
    }
    require(rid == (moving ? body['to'] : body['root']));
    final path = body['path'] as String;
    final source = path == owner._base.path
        ? owner._base
        : locations.validateRoot(item, path);
    require(windowsObjectId(source) == body['root']);
    final trees = body['trees'] as Map;
    final before = Map<String, String>.from(body['owned']);
    final after = moving
        ? Map<String, String>.from(body['next'])
        : ({...before}..removeWhere((k, _) => trees.containsKey(k)));
    if (!mapEquals(owned, before)) {
      // A crash after receipt replacement can only leave journal removal.
      // Never delete anything without the original ownership receipt.
      require(phase != 'prepare' && mapEquals(owned, after));
      for (final v in trees.keys.cast<String>()) {
        require(
          !exists(folder(source, v, hidden: true)) &&
              !exists(folder(source, v)),
        );
      }
      finish();
      return;
    }
    if (phase == 'prepare') {
      for (final v in trees.keys.cast<String>()) {
        final live = folder(source, v);
        final hidden = folder(source, v, hidden: true);
        require(exists(live) != exists(hidden));
        if (exists(hidden)) {
          require(_ReleaseTree(hidden).scan() == before[v]);
          hidden.renameSync(live.path);
        }
      }
      finish();
      return;
    }
    final active = body['active'] as String?;
    require(await owner._verifiedVersion(item) == active);
    if (active != null && after.containsKey(active)) {
      require(_ReleaseTree(folder(root, active)).scan() == after[active]);
    }
    if (moving) {
      for (final v in after.keys) {
        await owner._verify(folder(root, v), item, v);
        require(_ReleaseTree(folder(root, v)).scan() == after[v]);
      }
    }
    for (final v in trees.keys.cast<String>()) {
      final original = List<String>.from(trees[v]);
      require(
        sha256.convert(utf8.encode(jsonEncode(original))).toString() ==
            before[v],
      );
      final hidden = folder(source, v, hidden: true);
      final live = folder(source, v);
      if (moving && exists(live)) {
        require(
          !exists(hidden) &&
              _ReleaseTree(live).scan(checkIdle: true) == before[v],
        );
        live.renameSync(hidden.path);
      }
      require(!exists(live));
      if (!exists(hidden)) continue;
      final tree = _ReleaseTree(hidden)..scan(checkIdle: true, partial: true);
      final allowed = original.toSet();
      require(tree.rows.every(allowed.contains));
      final members = {
        for (final row in original)
          (jsonDecode(row) as List).first as String: jsonDecode(row) as List,
      };
      for (final entry in <FileSystemEntity>[
        ...tree.files,
        ...tree.dirs.reversed,
      ]) {
        final record = members[entry.path.substring(hidden.path.length)]!;
        windowsObjectId(entry, deleteIdentity: record[1] as String);
        owner.interruption?.call('deleted');
      }
    }
    receipts.commit(after);
    owner.interruption?.call('recorded');
    finish();
  }

  void finish() {
    checkWindowsPath(log.path);
    log.deleteSync();
    WindowsSnapshot.clear(owner.library);
  }
}
