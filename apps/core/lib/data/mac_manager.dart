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

  MacCatalog? catalogFor(String id) =>
      additionalMacApps.contains(id) ? apps : feed;
  MacRelease? _row(String id) => catalogFor(id)?.current.entries[id];
  bool stale(String id) => catalogFor(id)?.stale ?? false;
  bool recentlyVerified(String id) => catalogFor(id)?.recentlyVerified == true;

  Future<void> refresh({bool force = false}) async {
    await Future.wait([
      feed.refresh(force: force),
      if (apps case final extra?) extra.refresh(force: force),
    ]);
    // An unchanged revision, 304 or failed request can change badge freshness.
    _changed();
  }

  final bool arm64;
  MacStore? _store;
  static const _native = MethodChannel('dev.khonager.core/mac');
  bool get authorized => _store != null;
  Future<bool>? _grant;
  String _kind = 'home';
  String? _nativeRoot;
  bool _sessionOnly = false;
  bool _restoring = false;
  bool _launching = false;
  bool get sessionOnly => _sessionOnly;
  String get folderLabel => !authorized
      ? ''
      : switch (_kind) {
          'internal' => 'Core storage',
          'shared' => '/Applications/Core Library',
          _ => '~/Applications/Core Library',
        };
  bool get canChangeFolder =>
      !_closed &&
      _grant == null &&
      !_launching &&
      _downloads.isEmpty &&
      !restartRequired;

  Future<bool> authorize() async {
    if (_grant case final pending?) {
      final restoring = _restoring;
      if (await pending) return true;
      if (!restoring) return false;
    }
    return authorized || await changeFolder();
  }

  Future<bool> changeFolder() => _select('authorize');
  Future<bool> useCoreStorage() => _select('internalFolder');
  Future<void> get ready async {
    await _grant;
  }

  Future<bool> _select(String method) {
    if (!canChangeFolder) return Future.value(false);
    final pending = _access(method).whenComplete(() {
      _grant = null;
      _changed();
    });
    _grant = pending;
    if (method != 'restore') _changed();
    return pending;
  }

  String _accessError(Object error) => switch (error) {
    PlatformException(code: 'folder-location') => 'Choose Applications in your home folder (⇧⌘H) or the shared Applications folder.',
    PlatformException(code: 'folder-expired') => 'Folder access expired. Choose Applications again or switch to Core storage.',
    PlatformException(code: 'folder-unsafe') => 'Core needs a real folder you own. Choose your home Applications folder or Core storage.',
    _ => 'Cannot write to this folder. Choose a writable Applications folder or Core storage.',
  };

  void _forgetSelection() {
    _store = null;
    _nativeRoot = null;
    _sessionOnly = false;
    _confirmed = false;
    _local.clear();
    _unverified.clear();
    for (final id in _generation.keys.toList()) {
      _advance(id);
    }
  }

  Future<bool> _access(String method) async {
    try {
      final result = await _native.invokeMapMethod<String, Object?>(method);
      // Cancel keeps the last selection.
      if (_closed || result == null) return false;
      final path = result['path'], kind = result['kind'];
      if (path is! String ||
          kind is! String ||
          result['persistent'] is! bool ||
          !path.startsWith('/') ||
          !path.endsWith('/Applications') ||
          path
              .split('/')
              .skip(1)
              .any((s) => s.isEmpty || s == '.' || s == '..') ||
          !const {'shared', 'home', 'internal'}.contains(kind) ||
          (path == '/Applications') != (kind == 'shared')) {
        throw const FormatException('Invalid Mac install location');
      }
      _forgetSelection();
      _store = MacStore.atApplications(Directory(path));
      _nativeRoot = path;
      _kind = kind;
      _sessionOnly = result['persistent'] != true;
      _errors.clear();
      await _confirmIfReady();
      _changed();
      await inspect();
      return true;
    } catch (error) {
      _errors['access'] = _accessError(error);
      _changed();
      return false;
    }
  }

  Future<bool> _stillWritable() async {
    final root = _nativeRoot;
    if (root == null) return authorized;
    try {
      final result = await _native.invokeMapMethod<String, Object?>(
        'checkFolder',
      );
      if (result?['path'] != root) {
        throw PlatformException(code: 'folder-expired');
      }
      return !_closed && _nativeRoot == root && _grant == null;
    } catch (error) {
      if (_nativeRoot == root && !_closed && _grant == null) {
        _errors['access'] = _accessError(error);
        if (_downloads.isEmpty) _forgetSelection();
        _changed();
      }
      return false;
    }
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
      _restoring = true;
      unawaited(_select('restore').whenComplete(() => _restoring = false));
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
    final inspection = _store;
    for (final release in [
      ...feed.current.entries.values,
      ...?apps?.current.entries.values,
    ]) {
      if (_closed || !identical(inspection, _store)) return;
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
    if (_grant != null || _launching || _store == null) return;
    _launching = true;
    _changed();
    _errors.remove(id);
    try {
      await _store!.launch(row);
    } catch (_) {
      _errors[id] = 'macOS could not open the app. Close other copies and check the macOS security prompt.';
    } finally {
      _launching = false;
    }
    _changed();
  }

  Future<bool> isIdle(MacRelease r) async {
    final store = _store;
    if (store == null || busy(r.id) || _launching || !_current(r)) return false;
    try {
      await store.requireIdle(r);
      return identical(store, _store) && !_launching && !busy(r.id);
    } catch (_) {
      return false;
    }
  }

  Future<void> install(MacRelease r) => _install(r);

  Future<void> update(
    MacRelease r, {
    required MacInstalled expected,
    required bool Function() isSelected,
  }) => _install(r, expected: expected, isSelected: isSelected);

  Future<void> _install(
    MacRelease r, {
    MacInstalled? expected,
    bool Function()? isSelected,
  }) async {
    bool current() => _current(r) && (isSelected?.call() ?? true);
    if (expected != null && (!authorized || !current())) return;
    final id = r.id;
    if (busy(id) || !current() || (r.self && restartRequired)) return;
    if (!authorized && !await authorize()) return;
    if (_grant != null || !await _stillWritable()) return;
    if (busy(id) || !current() || _grant != null || !authorized) return;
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
      if (!current() || task.cancelled) return;
      if (expected != null &&
          (old?.build != expected.build || old?.version != expected.version)) {
        _errors[id] = 'The installed app changed. Check for updates again.';
        return;
      }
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
        if (!current()) task.cancel();
        _progress[id] = received / r.size;
        _changed();
      });
      if (task.cancelled || !current()) return;
      _progress.remove(id);
      _applying.add(id);
      _changed();
      if (expected == null) {
        await _store!.install(r, file, isCurrent: current);
      } else {
        await _store!.update(r, file, expected: expected, isCurrent: current);
      }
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
      if (!_closed && latest != null && authorized) {
        if (_errors.containsKey(id) && !await _stillWritable()) {
          _errors.remove(id);
        } else if (authorized) {
          await _read(latest);
        }
      }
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
