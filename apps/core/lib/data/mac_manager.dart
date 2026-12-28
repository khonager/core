import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../domain/mac_release.dart';
import '../domain/project.dart';
import '../platform/desktop_arch_stub.dart'
    if (dart.library.io) '../platform/desktop_arch.dart'
    as arch;
import '../platform/mac_store_stub.dart'
    if (dart.library.io) '../platform/mac_store.dart';
import 'game_catalog.dart';
import 'github.dart';
import 'linux_download.dart';

export '../domain/mac_release.dart' show MacInstalled;

class MacManager extends ChangeNotifier {
  MacManager(
    this.feed, {
    this.apps,
    MacStore? store,
    Directory? cache,
    bool? arm64,
  }) : assert(!feed.additional && (apps == null || apps.additional)),
       arm64 = arm64 ?? arch.macArm64,
       _store = store,
       _cache = cache;
  final MacCatalog feed;
  final MacCatalog? apps;

  MacCatalog? _source(String id) =>
      additionalMacApps.contains(id) ? apps : feed;
  MacRelease? _row(String id) => _source(id)?.current.entries[id];
  bool stale(String id) => _source(id)?.stale ?? false;
  Future<void> refresh({bool force = false}) async {
    await Future.wait([
      feed.refresh(force: force),
      if (apps case final extra?) extra.refresh(force: force),
    ]);
  }

  final bool arm64;
  MacStore? _store;
  static const _native = MethodChannel('dev.khonager.core/mac');
  bool get authorized => _store != null;
  Future<bool>? _grant;
  Future<bool> authorize() async {
    if (authorized) return true;
    if (_grant != null && await _grant!) return true;
    return _grant ??= _access(true).whenComplete(() => _grant = null);
  }

  Future<bool> _access(bool ask) async {
    try {
      final home = await _native.invokeMethod<String>(
        ask ? 'authorize' : 'restore',
      );
      if (!_closed && home != null && home.startsWith('/') && home != '/') {
        _store = MacStore(home: Directory(home));
        _errors.remove('access');
        await _confirmIfReady();
        _changed();
        await inspect();
        return true;
      }
    } catch (_) {
      /* A stale bookmark can be selected again. */
    }
    if (ask) {
      _errors['access'] =
          'Choose the Applications folder in your own home folder to continue.';
      _changed();
    }
    return false;
  }

  final Directory? _cache;
  final _local = <String, MacInstalled>{};
  final _downloads = <String, LinuxDownload>{};
  final _progress = <String, double>{};
  final _applying = <String>{};
  final _errors = <String, String>{};
  final _unverified = <String>{};
  final _generation = <String, int>{};
  bool _closed = false;
  bool restartRequired = false;
  bool _firstFrame = false, _confirmed = false;
  void start() {
    feed.addListener(_changedFeed);
    apps?.addListener(_changedFeed);
    if (authorized) {
      _changedFeed();
    } else {
      _grant = _access(false).whenComplete(() => _grant = null);
    }
    unawaited(refresh());
  }

  void _changedFeed() {
    _changed();
    unawaited(inspect());
  }

  void _changed() {
    if (!_closed) notifyListeners();
  }

  MacRelease? release(String id, bool dev) {
    final row = _row(id);
    if (row?.arch == 'arm64' && !arm64) return null;
    return row?.channel == (dev ? 'development' : 'stable') ? row : null;
  }

  MacInstalled? installed(String id) => _local[id];
  bool available(String id) =>
      release(id, true) != null || _local.containsKey(id);
  bool busy(String id) => _downloads.containsKey(id);
  double? progress(String id) => _progress[id];
  String? error(String id) => _unverified.contains(id)
      ? 'Core could not verify the app at this location. Existing files have been kept.'
      : _errors[id];
  bool _current(MacRelease r) =>
      !_closed && release(r.id, true)?.same(r) == true;
  int _advance(String id) => _generation[id] = (_generation[id] ?? 0) + 1;
  Future<void> confirmStartup() async {
    try {
      if (Platform.isMacOS) await _native.invokeMethod<void>('firstFrame');
      _firstFrame = true;
      await _confirmIfReady();
    } catch (_) {
      _errors['core'] = 'Could not confirm the first Core frame.';
      _changed();
    }
  }

  Future<void> _confirmIfReady() async {
    if (!_firstFrame || _store == null || _confirmed || _closed) return;
    _confirmed = true;
    try {
      await _store!.confirmStartup();
    } catch (_) {
      _errors['core'] =
          'Could not confirm the Core update. The previous app is retained.';
      _changed();
    }
  }

  Future<void> inspect() async {
    if (!authorized) return;
    for (final release in [
      ...feed.current.entries.values,
      ...?apps?.current.entries.values,
    ]) {
      if (_closed) return;
      if (release.arch == 'arm64' && !arm64) continue;
      if (!busy(release.id)) await _read(release);
    }
  }

  Future<void> _read(MacRelease r) async {
    final id = r.id;
    final generation = _advance(id);
    try {
      final app = await _store!.installed(r);
      if (!_current(r) || _generation[id] != generation) return;
      _unverified.remove(id);
      if (app == null) {
        _local.remove(id);
      } else {
        _local[id] = app;
      }
    } catch (_) {
      if (!_current(r) || _generation[id] != generation) return;
      _local.remove(id);
      _unverified.add(id);
    }
    _changed();
  }

  void cancel(String id) {
    if (!_applying.contains(id)) _downloads[id]?.cancel();
  }

  Future<void> launch(String id) async {
    final row = release(id, true);
    if (row == null ||
        row.self ||
        busy(id) ||
        !_local.containsKey(id) ||
        _closed) {
      return;
    }
    _errors.remove(id);
    try {
      await _store!.launch(row);
    } catch (_) {
      _errors[id] =
          'macOS could not open the app. Close other copies and check the macOS security prompt.';
    }
    _changed();
  }

  Future<void> install(MacRelease r) async {
    final id = r.id;
    if (busy(id) || !_current(r) || (r.self && restartRequired)) return;
    if (!authorized && !await authorize()) return;
    if (busy(id) || !_current(r)) return;
    final cache =
        _cache ??
        Directory(
          '${Platform.environment['HOME']}/Library/Caches/dev.khonager.core/releases',
        );
    final task = LinuxDownload(GitHub(client: feed.client), cache, mac: r);
    _downloads[id] = task;
    _errors.remove(id);
    _progress[id] = 0;
    _advance(id);
    _changed();
    try {
      final old = await _store!.installed(r);
      if (!_current(r) || task.cancelled) return;
      if ((r.self && old == null) || (old != null && old.build >= r.build)) {
        return;
      }
      final project = Project(
        id: id,
        repository: r.repo,
        name: id,
        description: '',
      );
      final download = LinuxBuild(
        version: r.version,
        dev: true,
        digest: 'sha256:${r.digest}',
        size: r.size,
        assetId: r.assetId,
        publicDownload: r.url,
        sha: r.commit,
      );
      final file = await task.fetch(project, download, (received) {
        if (!_current(r)) task.cancel();
        _progress[id] = received / r.size;
        _changed();
      });
      if (task.cancelled || !_current(r)) return;
      _progress.remove(id);
      _applying.add(id);
      _changed();
      await _store!.install(r, file, isCurrent: () => _current(r));
      if (r.self) restartRequired = true;
      try {
        await file.delete();
      } on FileSystemException {
        /* Cache cleanup only. */
      }
    } catch (_) {
      if (!task.cancelled) {
        _errors[id] = _applying.contains(id)
            ? 'Unable to verify or replace the app. Quit the installed app, check available space and retry.'
            : 'Download or identity check failed. Refresh the catalog and retry.';
      }
    } finally {
      _applying.remove(id);
      _downloads.remove(id);
      _progress.remove(id);
      final latest = _row(id);
      if (!_closed && latest != null) await _read(latest);
      _changed();
    }
  }

  @override
  void dispose() {
    _closed = true;
    for (final task in _downloads.values) {
      task.cancel();
    }
    feed.removeListener(_changedFeed);
    feed.dispose();
    apps?.removeListener(_changedFeed);
    apps?.dispose();
    super.dispose();
  }
}
