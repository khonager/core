import 'dart:async';

import 'package:flutter/foundation.dart';

import 'deck_updates.dart';
import 'game_catalog.dart';
import 'linux_game.dart';
import 'update_queue.dart';

/// Observes Library's verified offers. Never scans, submits or replaces queue
/// rows. Only shared public feeds for installed Development games are polled.
class DeckUpdateBadge extends ValueNotifier<bool> {
  DeckUpdateBadge(this.source, this.queue, {DateTime Function()? now})
    : _now = now ?? DateTime.now,
      super(false) {
    queue.addListener(_changed);
    source.core.addListener(_changed);
    for (final game in source.games) {
      watch(game);
    }
  }

  final DeckUpdates source;
  final UpdateQueue queue;
  final DateTime Function() _now;
  final _due = <GameCatalog, DateTime>{};
  final _minutes = <GameCatalog, int>{};
  bool _active = false, _closed = false, _polling = false;
  int _generation = 0;
  Timer? _timer;

  void watch(LinuxGame game) => game.addListener(_changed);

  set visible(bool active) {
    if (_active == active) return;
    _active = active;
    _changed();
  }

  bool get _ready =>
      !_closed &&
      _active &&
      !queue.busy &&
      !source.core.busy &&
      !source.games.any((g) => g.action != null);

  GameCatalog? _feed(LinuxGame game) {
    if (!game.dev ||
        game.installed == null ||
        game.differentChannel ||
        game.locked ||
        game.needsAccess ||
        game.checking) {
      return null;
    }
    final feed = game.library.gameFeedFor(game.project.id);
    return feed?.current.entries[game.project.id]?.supports(game.project) ==
            true
        ? feed
        : null;
  }

  void _changed() {
    if (_closed) return;
    _timer?.cancel();
    final generation = ++_generation;
    if (!_ready) {
      value = false;
      return;
    }
    final available = source.games.any(
      (g) => !g.checking && !g.cachedCatalog && source.forGame(g) != null,
    );
    final core = source.core;
    if (!available &&
        core.current != null &&
        core.offer != null &&
        !core.pending &&
        !core.checking &&
        core.error == null) {
      unawaited(_self(generation));
    } else {
      value = available;
    }
    if (_polling) return;
    final now = _now();
    DateTime? next;
    for (final game in source.games) {
      final feed = _feed(game);
      if (feed == null) continue;
      final due = _due.putIfAbsent(feed, () {
        final minutes = _minutes[feed] = feed.stale ? 30 : 15;
        return now.add(Duration(minutes: minutes));
      });
      if (next == null || due.isBefore(next)) next = due;
    }
    if (next != null) _timer = Timer(next.difference(now), _poll);
  }

  Future<void> _self(int generation) async {
    // The normal Core updater already verified ancestry. Reuse its offer
    // rather than periodically walking GitHub release history.
    var available = false;
    try {
      available = await source.forCore() != null;
    } catch (_) {
      // A missing or unreadable installation cannot qualify.
    }
    if (!_closed && generation == _generation) value = available;
  }

  Future<void> _poll() async {
    if (!_ready || _polling) return;
    _polling = true;
    try {
      final feeds = <GameCatalog>{};
      for (final game in source.games.toList()) {
        if (!_ready) return;
        final feed = _feed(game);
        if (feed == null || _due[feed]?.isAfter(_now()) != false) continue;
        // A desktop tool may have changed the receipt while Core was open.
        await game.refreshLocal();
        if (_feed(game) == feed) feeds.add(feed);
      }
      for (final feed in feeds) {
        if (!_ready) return;
        if (!source.games.any((g) => _feed(g) == feed)) continue;
        var fresh = false;
        try {
          // Retain the feed's ETag, five-minute TTL and in-flight coalescing.
          await feed.refresh();
          fresh = !feed.stale;
        } catch (_) {
          // Errors stay local to this feed and never trigger a prompt.
        }
        if (_closed) return;
        final minutes = _minutes[feed] = fresh
            ? 15
            : ((_minutes[feed] ?? 15) * 2).clamp(30, 120);
        _due[feed] = _now().add(Duration(minutes: minutes));
      }
    } finally {
      _polling = false;
      _changed();
    }
  }

  @override
  void dispose() {
    _closed = true;
    _timer?.cancel();
    queue.removeListener(_changed);
    source.core.removeListener(_changed);
    for (final game in source.games) {
      game.removeListener(_changed);
    }
    super.dispose();
  }
}
