import 'dart:convert';
import '../platform/windows_folders.dart' show windowsExecutableIdle;
export '../platform/windows_folders.dart' show windowsExecutableIdle;
import 'dart:io';

import '../domain/project.dart';
import '../platform/catalog_link.dart' show Item;
import 'library.dart';
import 'linux_download.dart' show LinuxBuild;
import 'update_queue.dart';
import 'windows_games.dart';

/// Use the same resolved releases and file verification as the Windows cards.
/// A portable Core installation has no managed Windows self-updater.
class WindowsUpdates extends UpdateSource {
  WindowsUpdates(
    this.library, {
    WindowsGames? manager,
    bool Function(File)? idle,
  }) : _games = manager ?? WindowsGames(library),
       _idle = idle ?? windowsExecutableIdle;

  final Library library;
  final WindowsGames _games;
  final bool Function(File) _idle;
  bool _closed = false, _active = false;

  @override
  String? warning;

  bool get _supported =>
      !_closed &&
      library.device.windows &&
      library.device.windowsX64 &&
      !library.device.android;

  LinuxBuild? _offer(Project project) {
    final dev = library.prefersDevelopment(project);
    final build = _games.localOffer(project, dev);
    if (build == null ||
        build.dev != dev ||
        (build.publicDownload == null && !library.github.connected)) {
      return null;
    }
    return build;
  }

  String _binding(Project p, String installed, LinuxBuild target) =>
      jsonEncode([
        p.id,
        p.repository,
        installed,
        target.dev,
        target.version,
        target.assetId,
        target.sha,
        target.digest,
        target.size,
        target.publicDownload?.toString(),
      ]);

  @override
  Future<List<UpdateItem>> scan({
    required bool refresh,
    bool Function()? automatic,
  }) async {
    warning = null;
    if (!_supported || _active) return [];
    if (refresh && automatic == null) {
      await Future.wait([
        ?library.gameCatalog?.refresh(force: true),
        ?library.extraGames?.refresh(force: true),
        ?library.gramGames?.refresh(force: true),
        ?library.windowsCatalog?.refresh(force: true),
      ]);
    }
    if (automatic == null &&
        (library.gameCatalog?.stale == true ||
            library.extraGames?.stale == true ||
            library.gramGames?.stale == true ||
            library.windowsCatalog?.stale == true)) {
      warning = 'Showing saved releases. Reconnect and refresh to check again.';
    }
    final result = <UpdateItem>[];
    for (final project in library.projects) {
      if (!_supported || automatic?.call() == false) break;
      final item = WindowsGames.localItem(project);
      if (item == null) continue;
      try {
        if (_offer(project) == null) continue;
        final installed = await _games.installed(item);
        if (installed == null || !_supported) continue;
        if (automatic != null) {
          // A quiet check never asks for credentials or refreshes a feed for
          // an uninstalled title. Use the same cached release objects as Library.
          if (!automatic()) break;
          final apps = library.windowsAppFeed(project)
              ? library.windowsCatalog
              : null;
          final games = library.gameFeedFor(project.id);
          final native = games?.current.entries.containsKey(project.id) == true
              ? games
              : null;
          if (refresh) {
            await apps?.refreshQuietly();
            await native?.refreshQuietly();
          }
          if (!_supported || !automatic()) break;
          if (apps?.recentlyVerified == false ||
              native?.recentlyVerified == false) {
            warning = 'Release data unavailable.';
            continue;
          }
        }
        final target = _offer(project);
        if (target == null || !_games.isUpgrade(item, installed, target)) {
          continue;
        }
        final exe = _games.verifiedExecutable;
        result.add(
          forDetails(
            project,
            item,
            installed,
            target,
            idle: exe != null && _idle(exe),
          ),
        );
      } on WindowsCatalogBehind {
        warning =
            'A newer Windows installation needs an updated catalog. Refresh or update Core.';
      } catch (_) {
        warning ??=
            'Some installations could not be verified. Check them in Library.';
      }
    }
    return result;
  }

  UpdateItem forDetails(
    Project project,
    Item item,
    String installed,
    LinuxBuild target, {
    bool idle = true,
  }) {
    final key = _binding(project, installed, target);
    return UpdateItem(
      id: project.id,
      title: project.name,
      icon: project.icon,
      installed: installed,
      version: target.version,
      development: target.dev,
      binding: key,
      bytes: target.size,
      disabledReason: idle
          ? null
          : 'Close ${project.name} and refresh to update.',
      apply: (run) => _apply(run, project, item, installed, target, key),
    );
  }

  Future<UpdateResult> _apply(
    UpdateRun run,
    Project p,
    Item item,
    String previous,
    LinuxBuild approved,
    String key,
  ) async {
    if (!_supported || _active || _games.busy) {
      throw const UpdateFailure(
        'Windows installer unavailable. Refresh and retry.',
      );
    }
    _active = true;
    void progress() {
      run.report(
        _games.status,
        progress: _games.progress,
        cancel: _games.progress != null && _games.busy ? _games.cancel : null,
      );
    }

    try {
      run.check();
      run.report('Checking installed files…');
      final current = await _games.installed(item);
      run.check();
      if (current == approved.version) return UpdateResult.installed;
      final live = library.projects.where((x) => x.id == p.id).singleOrNull;
      final target = live == null ? null : _offer(live);
      if (!_supported ||
          current != previous ||
          live == null ||
          target == null ||
          _binding(live, previous, target) != key) {
        throw const UpdateFailure(
          'Installation or release changed. Refresh to check again.',
        );
      }
      final exe = _games.verifiedExecutable;
      if (exe == null || !_idle(exe)) {
        throw UpdateFailure('Close ${p.name} and retry.');
      }
      UpdateFailure? veto;
      _games.updateGuard = (version, file) {
        if (!_supported ||
            run.cancelled ||
            version != previous ||
            file?.path != exe.path ||
            !library.projects.contains(live) ||
            (approved.publicDownload == null && !library.github.connected)) {
          veto = const UpdateFailure(
            'Installation changed. Refresh to check again.',
          );
        } else if (!_idle(exe)) {
          veto = UpdateFailure('Close ${p.name} and retry.');
        }
        return veto == null;
      };
      _games.addListener(progress);
      try {
        await _games.installLocal(live, approved: approved);
      } catch (_) {
        if (veto != null) throw veto!;
        rethrow;
      } finally {
        _games.updateGuard = null;
        _games.removeListener(progress);
      }
      if (veto != null) throw veto!;
      // installLocal reports verification/network failures as status text.
      // Only the verified installed files can complete the queue item.
      run.report('Checking installed files…');
      if (await _games.installed(item) == approved.version) {
        return UpdateResult.installed;
      }
      run.check();
      throw const UpdateFailure(
        'Update could not be verified. Check your connection and retry.',
      );
    } finally {
      _active = false;
    }
  }

  @override
  void dispose() {
    _closed = true;
    _games.dispose();
  }
}
