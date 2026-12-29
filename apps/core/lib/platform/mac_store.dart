import 'dart:convert';
import 'dart:io';

import '../domain/mac_release.dart';
import 'mac_archive.dart';
import 'mac_native.dart';

export '../domain/mac_release.dart' show MacInstalled;

Future<FileSystemEntityType> _type(String path) =>
    FileSystemEntity.type(path, followLinks: false);

Future<bool> _directory(Directory dir, {bool create = false}) async {
  var type = await _type(dir.path);
  if (type == FileSystemEntityType.notFound) {
    if (!create) return false;
    await dir.create();
    type = await _type(dir.path);
  }
  if (type != FileSystemEntityType.directory) {
    throw const FileSystemException('Unsafe application directory.');
  }
  return true;
}

bool _olderVersion(String candidate, String installed) {
  List<int> fields(String version) {
    final parts = version
        .replaceFirst('-dev.', '.')
        .split('.')
        .map(int.parse)
        .toList();
    if (parts.length == 3) parts.add(0x7fffffff);
    if (parts.length != 4) throw const FormatException('Invalid app version.');
    return parts;
  }

  final a = fields(candidate), b = fields(installed);
  for (var i = 0; i < 4; i++) {
    if (a[i] != b[i]) return a[i] < b[i];
  }
  return false;
}

/// The only replaceable object is the exact managed .app. Settings, saves,
/// documents and manually installed copies are outside the swap boundary.
class MacStore {
  MacStore({Directory? home})
    : _apps = Directory(
        '${home?.path ?? Platform.environment['HOME'] ?? ''}/Applications',
      ),
      _testHome = false,
      _running = Platform.resolvedExecutable,
      _build = const int.fromEnvironment('CORE_MAC_BUILD', defaultValue: 1),
      _native = MacNative();

  MacStore.atApplications(this._apps)
    : _testHome = false,
      _running = Platform.resolvedExecutable,
      _build = const int.fromEnvironment('CORE_MAC_BUILD', defaultValue: 1),
      _native = MacNative();

  MacStore.forTesting({
    required Directory home,
    String runningExecutable = '',
    int runningBuild = 1,
    MacNative? native,
  }) : _apps = Directory('${home.path}/Applications'),
       _testHome = true,
       _running = runningExecutable,
       _build = runningBuild,
       _native = native ?? MacNative();

  final Directory _apps;
  final bool _testHome;
  final String _running;
  final int _build;
  final MacNative _native;
  static final _busy = <String>{};
  Directory get _library => Directory('${_apps.path}/Core Library');
  Directory get _state => Directory('${_apps.path}/.core-managed');
  String get _core => '${_apps.path}/Core.app/Contents/MacOS/Core';
  File get _pending => File('${_state.path}/core/pending');

  Directory _live(MacRelease release) {
    if (!_apps.path.startsWith('/') ||
        !_apps.path.endsWith('/Applications') ||
        _apps.path
            .split('/')
            .skip(1)
            .any((s) => s.isEmpty || s == '.' || s == '..') ||
        !RegExp(r'^[a-z][a-z0-9-]{1,40}$').hasMatch(release.id) ||
        !RegExp(r'^[A-Za-z][A-Za-z0-9 _-]{0,80}$')
            .hasMatch(release.executable) ||
        release.bundle != '${release.executable}.app' ||
        (release.id == 'tipstroke') != (release.bundle == 'TipStroke.app') ||
        (release.self &&
            (release.bundle != 'Core.app' ||
                release.bundleId != 'dev.khonager.core'))) {
      throw const FormatException('Invalid managed app location.');
    }
    return Directory(
      '${release.self ? _apps.path : _library.path}/${release.bundle}',
    );
  }

  Future<T> _locked<T>(
    String id,
    Future<T> Function(Directory work) action,
  ) async {
    // Darwin's advisory file locks are process-scoped. Exclude two requests
    // from the UI isolate too, including launch during replacement.
    if (!_busy.add(id)) throw StateError('This app is busy.');
    try {
      final work = Directory('${_state.path}/$id');
      if (!await _directory(_apps, create: _testHome)) {
        throw const FileSystemException('Applications folder unavailable.');
      }
      for (final dir in [_state, work]) {
        await _directory(dir, create: true);
      }
      final lock = File('${work.path}/lock');
      final type = await _type(lock.path);
      if (type != FileSystemEntityType.notFound &&
          type != FileSystemEntityType.file) {
        throw const FileSystemException('Unsafe Mac install lock.');
      }
      final handle = await lock.open(mode: FileMode.append);
      try {
        await handle.lock(FileLock.exclusive);
        return await action(work);
      } finally {
        await handle.close();
      }
    } finally {
      _busy.remove(id);
    }
  }

  Future<MacInstalled?> installed(MacRelease release) async {
    final live = _live(release);
    if ((release.self && _running != _core) ||
        !await _directory(_apps) ||
        (!release.self && !await _directory(_library)) ||
        !await _directory(live)) {
      return null;
    }
    return _native.inspect(live, release, managed: !release.self);
  }

  Future<void> launch(MacRelease release) async {
    final live = _live(release);
    if (release.self) throw StateError('Reopen Core after updating.');
    await _locked(release.id, (_) async {
      if (await installed(release) == null) {
        throw StateError('App is not installed.');
      }
      await _native.launch(live);
    });
  }

  Future<void> _tipNotices(
    Directory work,
    Directory stage,
    MacRelease release,
  ) async {
    // TipStroke corrected its minimum macOS notice in build 220582539.
    final expectedMinimum = release.build <= 220582538 ? '12.0' : '13.0';
    final notices = Directory('${stage.path}/notices');
    final info = jsonDecode(
      await File('${notices.path}/TipStroke-macOS.json').readAsString(),
    );
    if (info is! Map ||
        info.length != 11 ||
        info['version'] != '${release.version}-dev.${release.build}' ||
        info['editor'] is! String ||
        !RegExp(r'^[0-9a-f]{40}$').hasMatch(info['editor']) ||
        info['revision'] != release.commit ||
        info['bundleId'] != 'dev.tipstroke.mac' ||
        info['bundleId'] != release.bundleId ||
        info['platform'] != 'macos-universal' ||
        jsonEncode(info['architectures']) != '["arm64","x86_64"]' ||
        info['minimumMacOS'] != expectedMinimum ||
        info['channel'] != 'Development' ||
        info['signing'] != 'ad-hoc' ||
        info['notarized'] != false ||
        info['testOnly'] != true) {
      throw const FormatException('Incorrect TipStroke release information.');
    }
    final target = Directory('${work.path}/notices-${release.digest}');
    if (!await _directory(target)) {
      _native.activate(notices, target, swap: false);
      return;
    }
    // A prior interruption can leave valid notices before the bundle swap.
    // Never overwrite a preexisting directory or follow links on a retry.
    await for (final part in notices.list(
      recursive: true,
      followLinks: false,
    )) {
      final path = target.path + part.path.substring(notices.path.length);
      if (part is Directory && await _directory(Directory(path))) continue;
      if (part is File &&
          await _type(path) == FileSystemEntityType.file &&
          await File(path).length() == await part.length() &&
          await File(path).readAsString() == await part.readAsString()) {
        continue;
      }
      throw const FormatException('Incorrect notices for this app.');
    }
  }

  Future<void> requireIdle(MacRelease release) =>
      _native.requireIdle(_live(release), release);

  Future<void> install(
    MacRelease release,
    File archive, {
    bool Function()? isCurrent,
  }) => _install(release, archive, isCurrent: isCurrent);

  Future<void> update(
    MacRelease release,
    File archive, {
    required MacInstalled expected,
    required bool Function() isCurrent,
  }) => _install(release, archive, expected: expected, isCurrent: isCurrent);

  Future<void> _install(
    MacRelease release,
    File archive, {
    MacInstalled? expected,
    bool Function()? isCurrent,
  }) async {
    void requireCurrent() {
      if (isCurrent != null && !isCurrent()) {
        throw StateError(
          'The selected release changed. Please check the new version.',
        );
      }
    }

    requireCurrent();
    final live = _live(release);
    if (release.self && (_running != _core || release.build <= _build)) {
      throw StateError('Open the current Core from ~/Applications to update.');
    }
    await _locked(release.id, (work) async {
      if (!release.self) await _directory(_library, create: true);
      final stage = await work.createTemp('staging-');
      try {
        final candidate = await extractMacBundle(
          archive: archive,
          stage: stage,
          bundle: release.bundle,
          size: release.size,
          digest: release.digest,
        );
        await _native.mark(candidate, release);
        final verified = await _native.inspect(
          candidate,
          release,
          managed: true,
        );
        if (verified.build != release.build ||
            verified.version != release.version) {
          throw const FormatException('Version does not match the catalog.');
        }

        if (release.id == 'tipstroke') await _tipNotices(work, stage, release);

        // Re-read the active bundle under lock just before committing.
        final current = await installed(release);
        // A queued replacement must never turn into a fresh install.
        if (expected != null &&
            (current?.build != expected.build ||
                current?.version != expected.version)) {
          throw StateError(
            'The installed app changed. Check for updates again.',
          );
        }
        if (current == null) {
          if (release.self) throw StateError('Core moved during update.');
          requireCurrent();
          _native.activate(candidate, live, swap: false);
          return;
        }
        if ((release.self && current.build != _build) ||
            current.build >= release.build ||
            _olderVersion(release.version, current.version)) {
          throw StateError('A newer or equal build is already installed.');
        }
        final previous = Directory('${work.path}/previous/${release.bundle}');
        await _directory(previous.parent, create: true);
        final rotate = await _directory(previous);
        if (rotate) {
          // An unrelated bundle in the recovery slot is never deleted.
          final old = await _native.inspect(
            previous,
            release,
            managed: !release.self,
          );
          if (old.build >= current.build) {
            // A previous run may have stopped between the two swaps.
            // Only recycle that candidate with a verified Core receipt.
            await _native.inspect(previous, release, managed: true);
            if (old.build > release.build) {
              throw StateError('A newer recovery bundle already exists.');
            }
          }
          await _native.requireIdle(previous, release);
        }
        await _native.requireIdle(live, release);
        if (release.self) {
          final flag = File('${stage.path}/pending');
          await flag.writeAsString('${release.build}', flush: true);
          await flag.rename(_pending.path);
        }
        // First place the verified candidate in the recovery slot. The
        // second atomic swap leaves the entire old app in that exact slot,
        // even on power loss immediately after activation.
        requireCurrent();
        _native.activate(candidate, previous, swap: rotate);
        try {
          _native.activate(previous, live, swap: true);
        } catch (_) {
          _native.activate(previous, candidate, swap: rotate);
          rethrow;
        }
      } finally {
        try {
          await stage.delete(recursive: true);
        } on FileSystemException {
          // Private temporary storage cleanup cannot reverse activation.
        }
      }
    });
  }

  /// Keep the previous Core bundle as an explicit recovery path, even after
  /// the first frame. Never relaunch or forcibly quit an app in the background.
  Future<void> confirmStartup() async {
    if (_running != _core ||
        !await _directory(_apps) ||
        !await _directory(_state) ||
        !await _directory(_pending.parent)) {
      return;
    }
    await _locked('core', (_) async {
      if (await _type(_pending.path) == FileSystemEntityType.file &&
          await _pending.length() <= 16 &&
          await _pending.readAsString() == '$_build') {
        await _pending.delete();
      }
    });
  }
}
