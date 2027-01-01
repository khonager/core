import 'dart:async';

import 'package:flutter/foundation.dart';

import '../domain/project.dart';
import 'core_updater.dart';
import 'linux_game.dart';
import 'update_queue.dart';

/// Uses the live Library instances, including their current channel, patch
/// plan, game-running lock, download cache and launcher handshake.
class DeckUpdates extends UpdateSource {
  DeckUpdates(this.games, this.core);
  final List<LinuxGame> games;
  final CoreUpdater core;
  bool _closed = false;
  @override
  String? warning;

  @override
  void dispose() => _closed = true;

  Future<void> _settle(Listenable source, bool Function() checking) async {
    if (!checking()) return;
    final ready = Completer<void>();
    void listener() {
      if (!checking() && !ready.isCompleted) ready.complete();
    }

    source.addListener(listener);
    try {
      await ready.future.timeout(const Duration(seconds: 25));
    } finally {
      source.removeListener(listener);
    }
  }

  void _partial() {
    warning =
        'Some updates could not be checked. Check your connection and refresh.';
  }

  @override
  Future<List<UpdateItem>> scan({required bool refresh}) async {
    warning = null;
    final found = <UpdateItem>[];
    final checked = <Object>{};
    for (final g in games.toList()) {
      if (_closed) return [];
      try {
        final loading = g.checking;
        if (loading) {
          await _settle(g, () => g.checking);
        } else if (g.action == null) {
          await g.refreshLocal();
        }
        if (_closed) return [];
        if (g.locked) {
          warning ??=
              'Busy games skipped. Close them and refresh to check again.';
          continue;
        }
        if (g.installed == null) {
          if (g.problem != null) _partial();
          continue;
        }
        if (g.differentChannel) continue;
        if (g.needsAccess) {
          warning ??= 'Connect GitHub in Library to check private games.';
          continue;
        }
        final feed = g.library.gameFeedFor(g.project.id);
        if (refresh && !loading) {
          await g.refresh(force: feed == null || checked.add(feed));
        }
        if (g.notice != null || g.cachedCatalog) _partial();
        final item = forGame(g);
        if (item != null) found.add(item);
      } catch (_) {
        _partial();
      }
    }
    if (_closed) return [];
    try {
      if (core.checking) {
        await _settle(core, () => core.checking);
      } else if (refresh && core.current != null) {
        await core.check();
      }
      if (core.error != null) _partial();
      final self = await forCore();
      if (self != null) found.add(self);
    } catch (_) {
      _partial();
    }
    return found;
  }

  Future<UpdateItem?> forCore() async {
    final installed = await core.installer.currentVersion();
    final build = core.offer;
    final sha = core.current;
    if (build != null &&
        installed != null &&
        sha != null &&
        !core.pending &&
        !core.busy &&
        !core.checking &&
        compareAvailableVersion(installed, build.version) == 1) {
      return UpdateItem(
        id: 'core',
        title: 'Core',
        icon: 'assets/icons/core.png',
        self: true,
        development: build.dev,
        installed: installed,
        version: build.version,
        bytes: build.size,
        binding: '$sha|${build.sha}|${build.digest}',
        apply: (run) async {
          final running = await core.installer.currentSha();
          final pending = await core.installer.pending();
          run.check();
          if (_closed ||
              running != sha ||
              pending ||
              core.current != sha ||
              core.busy ||
              core.checking ||
              core.pending ||
              core.offer?.digest != build.digest ||
              core.offer?.sha != build.sha ||
              core.offer?.version != build.version ||
              games.any((g) => g.locked)) {
            throw const UpdateFailure(
              'Close active games and refresh before updating Core.',
            );
          }
          void report() {
            if (core.staging) {
              run.report('Verifying Core…');
            } else if (core.downloading) {
              run.report(
                core.waiting ? 'Waiting for network…' : 'Downloading…',
                progress: core.bytes / build.size,
                cancel: core.cancel,
              );
            }
          }

          core.addListener(report);
          try {
            await core.update();
            if (core.pending) return UpdateResult.restart;
            throw UpdateFailure(
              core.error ?? 'Core could not be updated. Retry when online.',
            );
          } finally {
            core.removeListener(report);
          }
        },
      );
    }
    return null;
  }

  String? _binding(LinuxGame g, {bool displayed = false}) {
    final old = g.installed, next = g.offer;
    if (old == null ||
        next == null ||
        g.locked ||
        (g.checking && !displayed) ||
        g.needsAccess ||
        g.differentChannel ||
        !g.canInstall ||
        next.dev != g.dev ||
        old['digest'] is! String ||
        old['version'] is! String ||
        g.notice != null) {
      return null;
    }
    return [
      old['version'],
      old['digest'],
      next.dev,
      next.version,
      next.digest,
      next.size,
      next.sha,
      next.assetId,
      next.deltaDigest,
      next.runnerDigest,
      g.deltaBytes,
    ].join('|');
  }

  UpdateItem? forGame(LinuxGame g, {bool fullApproved = false}) {
    // The Library can already display a verified offer while a background
    // refresh is finishing. Capture exactly what was tapped, then wait and
    // revalidate the entire binding before starting any transfer.
    final binding = _binding(g, displayed: true);
    if (binding == null) return null;
    final build = g.offer!;
    final size = fullApproved ? build.size : g.deltaBytes ?? build.size;
    return UpdateItem(
      id: g.project.id,
      title: g.displayName,
      icon: g.project.icon,
      installed: g.installed!['version'],
      development: g.dev,
      version: build.version,
      bytes: size,
      binding: binding,
      apply: (run) async {
        Future<void> validate() async {
          if (g.checking) await _settle(g, () => g.checking);
          run.check();
          await g.refreshLocal();
          run.check();
          if (_closed || _binding(g) != binding) {
            throw const UpdateFailure(
              'Game open or update changed. Close the game and refresh.',
            );
          }
        }

        await validate();
        final full =
            fullApproved || (g.fullReason != null && g.deltaBytes == null);
        if (full && !fullApproved) {
          if (!await run.confirm(
            'Download the full game?',
            'No small update is available for ${g.displayName}. Download the full ${updateSize(build.size)} game?',
            'Download full',
          )) {
            return UpdateResult.skipped;
          }
          await validate();
        }
        void report() {
          if (g.action == GameAction.downloading) {
            run.report(
              g.waiting
                  ? 'Waiting for network…'
                  : g.tryingDelta
                  ? 'Downloading small update…'
                  : 'Downloading…',
              progress: g.tryingDelta && g.deltaBytes == null
                  ? null
                  : g.bytes / size,
              cancel: g.cancel,
            );
          } else if (g.action == GameAction.installing) {
            run.report('Verifying and installing…');
          }
        }

        g.addListener(report);
        try {
          await (full ? g.installFull() : g.install());
          final after = g.installed;
          if (after?['version'] == build.version &&
              after?['dev'] == build.dev &&
              after?['digest'] == build.digest) {
            return UpdateResult.installed;
          }
          throw UpdateFailure(
            g.problem ?? 'Update interrupted. Refresh and retry.',
          );
        } finally {
          g.removeListener(report);
        }
      },
    );
  }
}
