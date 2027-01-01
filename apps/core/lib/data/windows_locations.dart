part of 'windows_games.dart';

class WindowsMoveFailure implements Exception {
  const WindowsMoveFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

const _inUse = WindowsMoveFailure(
  'Another installation or move is active. Wait for it to finish and retry.',
);
const _closeFirst = WindowsMoveFailure('Close the app or game and retry.');
const _cancelled = WindowsMoveFailure(
  'Move cancelled. Your original installation is unchanged.',
);
String _under(String root, String name) => root.endsWith(Platform.pathSeparator)
    ? root + name
    : root + Platform.pathSeparator + name;
String _leaf(FileSystemEntity e) =>
    e.uri.pathSegments.lastWhere((v) => v.isNotEmpty);
bool _same(Directory a, Directory b) =>
    FileSystemEntity.identicalSync(a.path, b.path);

/// The local locator can only select a Core-managed directory. Missing disks
/// and damaged records must never be mistaken for a fresh installation.
class _WindowsLocations {
  _WindowsLocations(this.owner);
  final WindowsGames owner;
  Directory get base => owner._base;
  static final _held = <String>{};
  File get _file => File(_under(base.path, '.locations-v1.json'));

  Future<T> locked<T>(Future<T> Function() body) async {
    require(
      owner.library.device.windowsX64 &&
          !owner.library.device.android &&
          !owner._disposed,
    );
    final path = _under(base.path, '.operations.lock');
    if (!_held.add(path.toLowerCase())) throw _inUse;
    RandomAccessFile? lock;
    try {
      checkWindowsPath(path, allowMissing: true);
      try {
        lock = File(path).openSync(mode: FileMode.append);
        lock.lockSync(FileLock.exclusive, 0, 1);
      } on FileSystemException {
        throw _inUse;
      }
      return await runZoned(body, zoneValues: {this: true});
    } finally {
      _held.remove(path.toLowerCase());
      lock?.closeSync();
    }
  }

  Map<String, String> read() {
    final file = _file;
    checkWindowsPath(file.path, allowMissing: true);
    if (_type(file.path) == FileSystemEntityType.notFound) return {};
    require(file.lengthSync() <= 32768);
    final doc = jsonDecode(file.readAsStringSync()) as Map;
    final roots = Map<String, String>.from(doc['roots'] as Map);
    require(
      doc['version'] == 1 &&
          doc['hash'] ==
              sha256.convert(utf8.encode(jsonEncode(roots))).toString(),
    );
    require(
      roots.keys.every(
        (key) => key == 'default' || _titles.keys.any((i) => key == i.name),
      ),
    );
    return roots;
  }

  void write(Map<String, String> roots) {
    final path = _file.path;
    checkWindowsPath(path, allowMissing: true);
    final temp = base.createTempSync('.loc-');
    try {
      final next = File(_under(temp.path, 'new'));
      next.writeAsStringSync(
        jsonEncode({
          'version': 1,
          'roots': roots,
          'hash': sha256.convert(utf8.encode(jsonEncode(roots))).toString(),
        }),
        flush: true,
      );
      // The flushed record replaces the previous one on the same volume.
      next.renameSync(path);
    } finally {
      try {
        temp.deleteSync(recursive: true);
      } on FileSystemException {
        /* ignored scratch */
      }
    }
  }

  Directory root(Item item) {
    final override = read()[item.name];
    if (override == null) return base;
    return validateRoot(item, override);
  }

  Directory validateRoot(Item item, String override) {
    final dir = Directory(override);
    require(
      dir.isAbsolute &&
          _leaf(dir.parent) == 'CoreManagedGames' &&
          _leaf(dir).startsWith('_${_titles[item]}-') &&
          RegExp(r'^_[a-zA-Z0-9]+-[a-zA-Z0-9]{5,32}$').hasMatch(_leaf(dir)),
    );
    checkWindowsFolder(dir);
    return dir;
  }

  String get defaultLocation => read()['default'] ?? base.parent.path;

  Directory _parent(String path) {
    final dir = Directory(path);
    require(dir.isAbsolute);
    if (dir.uri.pathSegments.any(
      (s) => s.toLowerCase() == 'coremanagedgames',
    )) {
      throw const WindowsMoveFailure(
        'Choose a parent folder outside CoreManagedGames.',
      );
    }
    checkWritableWindowsFolder(dir);
    return dir;
  }

  Directory _container(Directory parent) {
    final dir = Directory(_under(parent.path, 'CoreManagedGames'));
    checkWindowsPath(dir.path, allowMissing: true);
    if (_type(dir.path) == FileSystemEntityType.notFound) dir.createSync();
    checkWritableWindowsFolder(dir);
    return dir;
  }

  Future<void> setDefault(String? path) async {
    try {
      await locked(() async {
        final roots = read();
        if (path == null) {
          roots.remove('default');
        } else {
          final parent = _parent(path);
          _container(parent);
          roots['default'] = parent.path;
        }
        write(roots);
      });
    } on WindowsMoveFailure {
      rethrow;
    } catch (_) {
      throw const WindowsMoveFailure(
        'Choose a writable local folder without links or junctions.',
      );
    }
  }

  /// This unique directory is both staging area and final destination.
  /// Interrupted copies stay invisible, even if a disk disappears at commit.
  Directory _allocate(Directory container, Item item) {
    final dir = container.createTempSync('_${_titles[item]}-');
    checkWindowsFolder(dir);
    return dir;
  }

  Directory installRoot(Item item, String? previous) {
    final existing = root(item);
    if (previous != null || read().containsKey(item.name)) return existing;
    final parent = _parent(defaultLocation);
    if (_same(parent, base.parent)) return base;
    return _allocate(_container(parent), item);
  }

  void activate(Item item, Directory prior, Directory next) {
    checkWindowsFolder(next);
    require(_same(root(item), prior));
    if (!_same(prior, next)) write(read()..[item.name] = next.path);
  }

  void _checkCancelled() {
    if (owner._disposed || owner._moveCancelled) throw _cancelled;
  }

  Future<String> move(Item item, String path, String expected) async {
    if (owner.busy || owner._disposed) throw _inUse;
    owner._moving = true;
    owner._moveCancelled = false;
    try {
      final result = await locked(() => _move(item, path, expected));
      owner._show(result);
      return result;
    } on WindowsMoveFailure catch (e) {
      owner._show(e.message);
      rethrow;
    } catch (_) {
      const e = WindowsMoveFailure(
        'Move interrupted. Reconnect both drives and reopen the installation to check recovery.',
      );
      owner._show(e.message);
      throw e;
    } finally {
      owner._moving = false;
      owner._show(owner.status);
    }
  }

  Future<String> _move(Item item, String path, String expected) async {
    owner._show('Checking installation…');
    final source = root(item);
    final parent = _parent(path);
    if (await owner.installed(item) != expected) {
      throw const WindowsMoveFailure(
        'Installation changed. Check the version and try again.',
      );
    }
    final from = _same(source, base) ? source.parent : source.parent.parent;
    if (_same(parent, from)) return 'Already in this folder.';
    final files = <File, FileStat>{};
    final dirs = <Directory>[];
    final versions = <String, File>{};
    var bytes = 0;
    // Include verified rollback versions. Never sweep sibling folders,
    // documents or manually extracted copies into a move.
    for (final version in owner._versions(item).keys) {
      _checkCancelled();
      final folder = owner._release(item, version);
      if (_type(folder.path) == FileSystemEntityType.notFound) continue;
      final exe = await owner._verify(folder, item, version);
      if (!owner._idle(exe)) throw _closeFirst;
      versions[version] = exe;
      dirs.add(folder);
      for (final e in folder.listSync(recursive: true, followLinks: false)) {
        checkWindowsPath(e.path);
        if (e is Directory) {
          dirs.add(e);
          continue;
        }
        if (e is! File) throw const FormatException();
        final stat = e.statSync();
        bytes += stat.size;
        files[e] = stat;
      }
    }
    require(versions.containsKey(expected));
    if (owner._free(parent) < bytes + files.length * 4096 + 8 * 1024 * 1024) {
      throw const WindowsMoveFailure(
        'Not enough free space. Choose another drive.',
      );
    }
    _checkCancelled();
    final dest = _allocate(_container(parent), item);
    bool committed = false;
    try {
      String copyPath(FileSystemEntity sourceEntry) {
        final name = sourceEntry.path.substring(source.path.length + 1);
        final target = _under(dest.path, name);
        checkWindowsPath(target, allowMissing: true);
        return target;
      }

      dirs.sort((a, b) => a.path.length.compareTo(b.path.length));
      for (final d in dirs) {
        Directory(copyPath(d)).createSync();
      }
      var done = 0;
      for (final e in files.entries) {
        _checkCancelled();
        checkWindowsPath(e.key.path);
        final target = File(copyPath(e.key))..createSync(exclusive: true);
        final sink = await target.open(mode: FileMode.writeOnly);
        try {
          await for (final chunk in e.key.openRead(0, e.value.size)) {
            _checkCancelled();
            await sink.writeFrom(chunk);
            done += chunk.length;
            if (done == bytes || done % (1024 * 1024) < chunk.length) {
              owner._show('Copying files…', progress: done / bytes);
            }
          }
          await sink.flush();
        } finally {
          await sink.close();
        }
      }
      require(done == bytes);
      owner._show('Verifying copied files…');
      for (final version in versions.keys) {
        _checkCancelled();
        await owner._verify(
          Directory(copyPath(owner._release(item, version))),
          item,
          version,
        );
      }
      require(await owner.installed(item) == expected);
      _checkCancelled();
      for (final exe in versions.values) {
        if (!owner._idle(exe)) throw _closeFirst;
      }
      for (final e in files.entries) {
        checkWindowsPath(e.key.path);
        final now = e.key.statSync();
        require(now.size == e.value.size && now.modified == e.value.modified);
      }
      // Only rebind versions with a valid original physical ownership seal.
      final receipts = _Retention(owner, item);
      final movedSeals = <String, String>{};
      if (Platform.isWindows) {
        final owned = receipts.read();
        for (final version in versions.keys) {
          if (!owned.containsKey(version)) continue;
          final original = owner._release(item, version);
          require(
            _ReleaseTree(original).scan(checkIdle: true) == owned[version],
          );
          movedSeals[version] = _ReleaseTree(
            Directory(copyPath(original)),
          ).scan();
        }
      }
      _checkCancelled();
      if (Platform.isWindows) {
        final txn = _WindowsCleanup(owner, item);
        final originals = receipts.read();
        txn.begin(
          {for (final v in movedSeals.keys) v: originals[v]!},
          active: expected,
          destination: dest,
          next: movedSeals,
        );
        activate(item, source, dest);
        committed = true;
        owner.interruption?.call('moved');
        await txn.recover();
        return movedSeals.length == versions.length
            ? 'Moved and verified.'
            : 'Copied and verified. Unreceipted originals kept in the old folder.';
      }
      activate(item, source, dest);
      committed = true;
      // Delete only the files inspected above. Never recursively delete a
      // previous installation that might now contain additional user files.
      try {
        for (final e in files.keys) {
          checkWindowsPath(e.path);
          e.deleteSync();
        }
        for (final d in dirs.reversed) {
          checkWindowsFolder(d);
          d.deleteSync();
        }
        if (!_same(source, base) && source.listSync().isEmpty) {
          source.deleteSync();
        }
      } on FileSystemException {
        return 'Moved. Some original files remain in the old folder.';
      }
      return 'Moved and verified.';
    } finally {
      if (!committed) {
        try {
          checkWindowsFolder(dest);
          dest.deleteSync(recursive: true);
        } catch (_) {
          /* disconnected drive */
        }
      }
    }
  }
}
