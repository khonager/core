import 'dart:io';
import '../domain/game_feed.dart';
import 'catalog_cache.dart' show CatalogCache;

CatalogCache openCatalogCache({
  bool windowsApps = false,
  bool extra = false,
  bool gram = false,
  bool shadow = false,
}) {
  final env = Platform.environment;
  if (Platform.isWindows) {
    final local = env['LOCALAPPDATA'];
    if (local == null || !RegExp(r'^[A-Za-z]:\\').hasMatch(local)) {
      throw StateError('Missing application data directory.');
    }
    return LinuxCatalogCache(
      Directory(local),
      windowsApps: windowsApps,
      extra: extra,
      gram: gram,
      shadow: shadow,
    );
  }
  final xdg = env['XDG_DATA_HOME'], home = env['HOME'];
  if (xdg != null && xdg.startsWith('/')) {
    return LinuxCatalogCache(
      Directory(xdg),
      extra: extra,
      gram: gram,
      shadow: shadow,
    );
  }
  if (home == null || !home.startsWith('/')) {
    throw StateError('Missing Linux data directory.');
  }
  return LinuxCatalogCache(
    Directory('$home/.local/share'),
    extra: extra,
    gram: gram,
    shadow: shadow,
  );
}

class LinuxCatalogCache implements CatalogCache {
  LinuxCatalogCache(
    Directory data, {
    this.windowsApps = false,
    this.extra = false,
    this.gram = false,
    this.shadow = false,
    this.history = false,
  }) : root = Directory('${data.path}/khonager-core');
  final Directory root;
  final bool windowsApps, extra, gram, shadow, history;
  @override
  CatalogCache get eosHistory => LinuxCatalogCache(root.parent, history: true);
  String get _stem => history
      ? 'public-eos-history-v1'
      : shadow
      ? 'public-shadow-native-v1'
      : gram
      ? 'public-gram-v1'
      : extra
      ? "public-extra-v1"
      : windowsApps
      ? 'public-windows-v3'
      : 'public-games-v1';
  File get _feed => File('${root.path}/$_stem.json');
  static final _writing = <String>{};
  void _check(String path, FileSystemEntityType expected) {
    final type = FileSystemEntity.typeSync(path, followLinks: false);
    if (type != FileSystemEntityType.notFound && type != expected) {
      throw const FileSystemException('Unsafe catalog cache');
    }
  }

  @override
  String? read() {
    _check(root.path, FileSystemEntityType.directory);
    final file = _feed;
    _check(file.path, FileSystemEntityType.file);
    if (!file.existsSync() || file.lengthSync() > gameFeedLimit * 2 + 1024) {
      return null;
    }
    return file.readAsStringSync();
  }

  @override
  Future<void> replace(String data, void Function(String?) checkCurrent) async {
    // POSIX record locks are per-process. Exclude concurrent writers in the
    // UI isolate as well. A busy writer leaves this instance on its last feed.
    if (!_writing.add(_stem)) throw StateError('Busy catalog cache');

    try {
      _check(root.path, FileSystemEntityType.directory);
      await root.create(recursive: true);
      _check(root.path, FileSystemEntityType.directory);
      final lock = File('${root.path}/$_stem.lock');
      _check(lock.path, FileSystemEntityType.file);
      final handle = await lock.open(mode: FileMode.append);
      try {
        await handle.lock(FileLock.exclusive);
        checkCurrent(read());
        final stage = await root.createTemp('.games-');
        try {
          final tmp = File('${stage.path}/pending.json');
          await tmp.writeAsString(data, flush: true);
          await tmp.rename(_feed.path);
        } finally {
          try {
            await stage.delete(recursive: true);
          } on FileSystemException {
            // Cleanup cannot reverse a successful rename.
          }
        }
      } finally {
        await handle.close();
      }
    } finally {
      _writing.remove(_stem);
    }
  }
}
