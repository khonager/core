import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../domain/project.dart';
import '../platform/linux_store.dart';
import '../platform/steam_shortcuts.dart' show SteamShortcuts;
import '../platform/linux_archive.dart';
import 'linux_updates.dart';
import 'eos_plan.dart';
import 'github.dart';
import 'github_auth.dart';
import 'library.dart';
import 'linux_download.dart';

enum GameAction { checking, downloading, installing, running, removing }

class LinuxGame extends ChangeNotifier {
  LinuxGame(
    this.library,
    this.project, {
    LinuxStore? store,
    Directory? offline,
    Directory? cache,
  }) : store =
           store ??
           LinuxStore(
             keepPrevious: () =>
                 library.preferences.getBool('linux.keepPrevious') ?? false,
           ),
       offline =
           offline ??
           Directory(
             '${File(Platform.resolvedExecutable).parent.path}/offline',
           ),
       cache =
           cache ??
           Directory(
             '${Platform.environment['XDG_CACHE_HOME'] ?? '${Platform.environment['HOME']}/.cache'}/khonager-core-downloads',
           ),
       dev = library.prefersDevelopment(project) {
    library.gameFeedFor(project.id)?.addListener(_catalogChanged);
  }

  String get displayName =>
      project.id == 'elemental' ? SteamShortcuts.eos : project.name;

  void _catalogChanged() {
    if (!_disposed &&
        action == null &&
        library
                .gameFeedFor(project.id)
                ?.current
                .entries[project.id]
                ?.supports(project) ==
            true) {
      _choose();
    }
  }

  final Project project;
  late final Project _source =
      library.gramGames?.current.entries['gram']?.supports(project) == true
      ? Project(
          id: project.id,
          name: project.name,
          description: project.description,
          repository: 'khonager/core',
          linuxX64: {...project.linuxX64!, 'private': false},
        )
      : project.linuxReleaseProject;
  static String label(String version) => version
      .replaceFirst('+p2.', ' · P2 fix ')
      .replaceFirst('+fx.', ' · FX preview ');
  final Library library;
  final LinuxStore store;
  final Directory offline, cache;
  bool dev;
  bool _disposed = false;
  List<Release> _releases = [];
  Map<String, dynamic>? installed;
  LinuxBuild? offer;
  LinuxDownload? _transfer;
  GameAction? action;
  bool checking = false, external = false;
  int bytes = 0;
  bool tryingDelta = false;
  String? problem, notice;

  EosPlan? get _plan => EosPlan.find(
    project,
    offer,
    installed,
    library.gameFeedFor(project.id)?.bridges ?? const {},
  );
  int? get deltaBytes => _plan?.bytes;
  (Object?, String?) get _selection => (installed?['digest'], offer?.digest);
  (Object?, String?)? _failed;
  String? _failure;
  bool get deltaFailed =>
      _failed != null && _failed == _selection && dev && canInstall;
  String? get fullReason {
    if (!project.developmentFeed ||
        installed == null ||
        !canInstall ||
        offer!.local != null) {
      return null;
    }
    if (deltaFailed) return _failure;
    if (differentChannel) return 'Switching channels requires the full game.';
    if (deltaBytes != null) return null;
    if (library.gameFeedFor(project.id)?.bridgesUnavailable == true) {
      return 'Could not check earlier patches. Check again when online.';
    }
    return 'No compatible small update from ${installed!['version']}.';
  }

  bool get locked => action != null || external;
  bool get isPrivate => _source.linuxX64!['private'] == true;
  bool get needsAccess => isPrivate && !library.github.connected;
  bool get cachedCatalog =>
      dev &&
      library.gameFeedFor(project.id)?.stale == true &&
      library
              .gameFeedFor(project.id)
              ?.current
              .entries[project.id]
              ?.supports(project) ==
          true;
  bool get differentChannel => installed != null && installed!['dev'] != dev;
  bool get canInstall {
    if (offer == null) return false;
    if (installed == null) return true;
    if (installed!['digest'] == offer!.digest) return false;
    // Only a verified predecessor may advance within the same game version.
    final pin = project.linuxX64?['publicRevision'];
    final base = project.linuxX64?['nativeTar'];
    if (dev &&
        installed!['dev'] == true &&
        pin is Map &&
        base is Map &&
        offer!.digest == pin['digest'] &&
        offer!.version == pin['version'].replaceFirst('-', '+')) {
      final prior = installed!['version'];
      final expected = base['tag'] == 'native-v$prior'
          ? base['digest']
          : pin['previousRevisions']?[prior];
      if (expected is String && installed!['digest'] == expected) return true;
    }
    return differentChannel ||
        (compareAvailableVersion(installed!['version'], offer!.version) ?? 0) >
            0;
  }

  String get executable => project.linuxPath(
    project.linuxX64!['executable'],
    installed?['version'] ?? '',
  );

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  // Resolve both channels on refresh without changing the user's selection.
  bool _otherChannelAvailable = false;
  bool get hasLocalRoute =>
      installed != null || offer != null || _otherChannelAvailable;

  LinuxBuild? _buildFor(bool development) {
    if (project.id == 'gram') {
      final game = library.gramGames?.current.entries[project.id];
      if (game != null && game.supports(project)) {
        return development ? LinuxBuild.catalog(game) : null;
      }
      return development && library.github.connected
          ? LinuxBuild.gram(project, _releases, windows: false)
          : null;
    }
    final home = Platform.environment['HOME'];
    final candidate = LinuxBuild.latest(
      _source,
      _releases,
      development,
      offline,
      downloads: home != null && home.startsWith('/')
          ? Directory('$home/Downloads')
          : null,
    );
    final game = library.gameFeedFor(project.id)?.current.entries[project.id];
    if (development &&
        game != null &&
        game.supports(project) &&
        !(library.gameFeedFor(project.id)?.stale == true &&
            candidate?.local != null)) {
      return LinuxBuild.catalog(game);
    }
    return candidate;
  }

  // Odd Shift's public Development build is pinned in Core. Its REST
  // endpoint only describes Stable, so a failed Stable check is unrelated.
  bool get _oddPreview =>
      project.id == 'odd-shift' && dev && offer?.publicDownload != null;

  void _choose() {
    offer = _buildFor(dev);
    if (_oddPreview) notice = null;
    if ((_selection != _failed && offer != null) || !dev) _failed = null;
    _otherChannelAvailable =
        offer == null && installed == null && _buildFor(!dev) != null;
    _changed();
  }

  Future<void> select(bool value) async {
    if (locked || value == dev) return;
    final wasOddPreview = _oddPreview;
    dev = value;
    problem = null;
    _choose();
    if (wasOddPreview && _releases.isEmpty && !checking) {
      unawaited(refresh(force: false));
    }
    if (dev &&
        project.developmentFeed &&
        installed?['dev'] == true &&
        canInstall &&
        deltaBytes == null &&
        !checking) {
      unawaited(refresh(force: false));
    }
    try {
      if (await library.rememberChannel(project, dev)) return;
    } catch (_) {}
    notice = 'Could not remember the channel.';
    _changed();
  }

  Timer? _busyRetry;
  int _localRead = 0;

  Future<void> _readInstalled() async {
    final serial = ++_localRead;
    _busyRetry?.cancel();
    final entry = await store.localEntry(project.id);
    final busy = entry != null && await store.running(project.id);
    if (_disposed || serial != _localRead) return;
    installed = entry;
    external = busy;
    if (busy) {
      // Steam can return focus before the external game drops its lock.
      _busyRetry = Timer(const Duration(seconds: 2), refreshLocal);
    }
  }

  Future<void> refreshLocal() async {
    if (_disposed || action != null) return;
    if (installed == null) {
      action = GameAction.checking;
      _changed();
    }
    try {
      await _readInstalled();
    } catch (_) {
      installed = null;
      external = false;
      problem = 'Could not read installed files. Reinstall to repair.';
    } finally {
      if (action == GameAction.checking) action = null;
      if (!_disposed && action == null) _choose();
    }
  }

  Future<void> refresh({bool force = true}) async {
    if (_disposed || action != null) return;
    if (checking) return refreshLocal();
    checking = true;
    problem = notice = null;
    if (isPrivate) _releases = [];
    try {
      await refreshLocal();
      if (_disposed) return;
      if (needsAccess || _oddPreview) return;
      final catalog = library.gameFeedFor(project.id);
      if (catalog != null &&
          catalog.current.entries[project.id]?.supports(project) == true) {
        await catalog.refresh(force: force);
        if (_disposed || action != null) return;
        _choose();
        if (project.developmentFeed &&
            dev &&
            installed?['dev'] == true &&
            canInstall &&
            offer!.runnerDigest != null &&
            offer!.preview?.deltaDigest != null &&
            EosPlan.find(project, offer, installed, const {}) == null) {
          await catalog.loadBridges(force: force);
          if (!_disposed && action == null) _choose();
        }
        return;
      }
      final source = library.releaseSource(_source);
      if (isPrivate) await library.ensureAuth();
      final account = source.headers['Authorization'];
      final releases = _source.developmentFeed
          ? await checkCoreMetadata(
              source,
              library.coreQuota,
              (client) => client.releases(_source, revalidate: force),
            )
          : await source.releases(_source, revalidate: force);
      if (_disposed || account != source.headers['Authorization']) {
        return;
      }
      if (_source.developmentFeed && releases.isEmpty) {
        notice = 'No verified Development build found. Refresh to try again.';
      }
      _releases = releases;
      if (action != null) return;
      _choose();
    } catch (e) {
      if (_oddPreview) return;
      notice = switch (e) {
        GitHubException(statusCode: 429) || GitHubException(statusCode: 403)
            when library.releaseSource(_source).rateLimited ||
                e.statusCode == 429 =>
          'GitHub is limiting update checks. Try again later. Installed games work offline.',
        GitHubAuthException() || GitHubException(statusCode: 401)
            when isPrivate =>
          'GitHub access expired. Reconnect in GitHub access.',
        _ when isPrivate =>
          'Update check failed. Check your network and GitHub access.',
        _ => 'Could not check for updates. Try again when online.',
      };
    } finally {
      checking = false;
      _changed();
      _recover();
    }
  }

  bool get waiting => _transfer?.waiting ?? false;
  TransferIntent? _intent;
  void cancel() {
    _intent?.clear();
    _transfer?.cancel();
  }

  TransferIntent _request(LinuxBuild build, String mode) => TransferIntent(
    cache,
    project.id,
    build,
    installed?['digest']?.toString() ?? 'absent',
    mode,
  );
  void _recover() {
    final b = offer;
    if (_disposed ||
        b == null ||
        b.local != null ||
        locked ||
        !canInstall ||
        needsAccess ||
        isPrivate ||
        problem != null) {
      return;
    }
    final mode = _plan != null
        ? 'patch'
        : installed != null && b.deltaDigest != null
        ? 'delta'
        : 'archive';
    if (_request(b, mode).matches) {
      unawaited(_install(full: false, recover: true));
    } else if (_request(b, 'full').matches) {
      unawaited(_install(full: true, recover: true));
    }
  }

  Future<void> install() => _install(full: false);

  Future<void> installFull() async {
    if (deltaFailed ||
        (!checking && deltaBytes == null && fullReason != null)) {
      await _install(full: true);
    }
  }

  Future<void> _install({required bool full, bool recover = false}) async {
    if (locked || !canInstall) return;
    final build = offer!;
    final plan = full ? null : _plan;
    if (!full &&
        plan == null &&
        project.developmentFeed &&
        installed?['dev'] == true &&
        build.dev &&
        build.local == null) {
      problem = 'Review the full download in the game library.';
      _changed();
      return;
    }
    final selection = _selection;
    _failed = null;
    problem = null;
    bytes = 0;
    tryingDelta = plan != null;
    final transfer = _transfer = LinuxDownload(
      library.releaseSource(_source),
      cache,
      onWait: (_) => _changed(),
    );
    final intent = _intent = _request(
      build,
      full
          ? 'full'
          : plan != null
          ? 'patch'
          : installed != null && build.deltaDigest != null
          ? 'delta'
          : 'archive',
    );
    if (build.local == null && !isPrivate) intent.begin();
    action = build.local == null
        ? GameAction.downloading
        : GameAction.installing;
    _changed();
    try {
      if (isPrivate && build.local == null) await library.ensureAuth();
      final before = installed;
      final expected = project.developmentFeed && before?['dev'] == true
          ? (
              version: before!['version'] as String,
              digest: before['digest'] as String,
            )
          : null;
      Future<void> commit(File file, {LinuxDelta? delta}) async {
        if (transfer.cancelled) return;
        if (recover) {
          notice =
              'Download complete. Select the update again to verify and install.';
          _changed();
          return;
        }
        action = GameAction.installing;
        _changed();
        await store.install(
          id: project.id,
          name: displayName,
          executable: project.linuxPath(
            project.linuxX64!['executable'],
            build.version,
          ),
          requiredFiles: (project.linuxX64!['files'] as List)
              .cast<String>()
              .map((path) => project.linuxPath(path, build.version))
              .toList(),
          archive: file,
          delta: delta,
          runnerDigest: build.runnerDigest,
          requireEmpty: build.runnerDigest != null && before == null,
          expectedBaseDigest: before?['digest'] as String?,
          expectedDevelopment: expected,
          repairDevelopment:
              full && expected != null && build.runnerDigest != null,
          digest: build.digest,
          size: build.size,
          version: build.version,
          dev: build.dev,
          sha: build.sha,
          cancelled: () => transfer.cancelled,
        );
      }

      if (plan != null) {
        try {
          final update = await plan.download(_source, before!, transfer, (
            value,
          ) {
            if (value < bytes ||
                bytes == 0 ||
                value - bytes >= 65536 ||
                value == plan.bytes) {
              bytes = value;
              _changed();
            }
          });
          await commit(update.patch, delta: update.delta);
        } catch (e) {
          if (transfer.cancelled) return;
          _failed = selection;
          problem = _failure = switch (e) {
            FormatException() when action == GameAction.installing =>
              'Game files or patch failed verification. Your installation is unchanged.',
            FormatException() =>
              'Patch does not match the verified release or installed version.',
            _ when action == GameAction.installing =>
              'Could not apply the patch. Close the game and check free space.',
            _ => 'Small download interrupted. Retry to resume.',
          };
        } finally {
          tryingDelta = false;
        }
        // A patch failure is never consent to download the full archive.
        return;
      }
      if (!full && before != null && build.deltaDigest != null) {
        tryingDelta = true;
        _changed();
        try {
          final update = await linuxUpdate(_source, build, before, transfer);
          if (update != null) {
            await commit(update.patch, delta: update.delta);
            return;
          }
        } catch (e) {
          if (transfer.cancelled) return;
          if (recover ||
              e is IOException ||
              e is TimeoutException ||
              e is GitHubException) {
            rethrow;
          }
          action = GameAction.downloading;
        } finally {
          tryingDelta = false;
          _changed();
        }
      }
      if (transfer.cancelled || (recover && intent.mode == "delta")) return;
      final file = await transfer.fetch(_source, build, (value) {
        if (value < bytes ||
            bytes == 0 ||
            value - bytes >= 131072 ||
            value == build.size) {
          bytes = value;
          _changed();
        }
      });
      await commit(file);
      if (transfer.cancelled) return;
      if (!recover && build.local == null) {
        try {
          await file.delete();
        } on FileSystemException {
          /* Cache cleanup is optional. */
        }
      }
    } catch (e) {
      if (!transfer.cancelled || e is TimeoutException) {
        problem = action == GameAction.downloading
            ? 'Download interrupted. Retry to resume.'
            : 'Could not verify or install this build. Check disk space and close the game.';
      }
    } finally {
      tryingDelta = false;
      _transfer = null;
      if (!_disposed) intent.clear();
      _intent = null;
      await _finish();
    }
  }

  Future<void> _finish() async {
    try {
      await _readInstalled();
    } catch (_) {
      problem = 'Could not verify local files. Refresh to retry.';
    }
    action = null;
    _choose();
  }

  Future<void> play() async {
    if (locked || installed == null) return;
    action = GameAction.running;
    problem = null;
    _changed();
    try {
      final code = await store.launch(project.id, executable);
      if (code != 0) problem = 'The game exited with code $code.';
    } catch (_) {
      problem = 'Could not launch this game. Check the installed files.';
    } finally {
      await _finish();
    }
  }

  Future<void> uninstall() async {
    if (locked || installed == null) return;
    action = GameAction.removing;
    problem = null;
    _changed();
    try {
      await store.uninstall(project.id);
    } catch (_) {
      problem = 'Could not remove the game. Close it and try again.';
    } finally {
      await _finish();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    library.gameFeedFor(project.id)?.removeListener(_catalogChanged);
    _busyRetry?.cancel();
    _transfer?.cancel();
    super.dispose();
  }
}
