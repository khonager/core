import 'dart:async';
import 'package:flutter/widgets.dart';

import 'library.dart';
import 'windows_updates.dart';

/// Read-only indicator for a running Core window. It never owns an install
/// or alters rows being reviewed in Updates.
class WindowsUpdateBadge extends ValueNotifier<bool>
    with WidgetsBindingObserver {
  WindowsUpdateBadge(this.library, {WindowsUpdates? source})
    : _source = source ?? WindowsUpdates(library),
      super(false) {
    final binding = WidgetsBinding.instance;
    binding.addObserver(this);
    final current = binding.lifecycleState;
    _active = current == null || current == AppLifecycleState.resumed;
    library.addListener(_settings);
    library.updates!.addListener(_queue);
    _busy = library.updates!.busy;
    _settings();
  }
  final Library library;
  final WindowsUpdates _source;
  bool _active = false,
      _closed = false,
      _checking = false,
      _again = false,
      _busy = false;
  Timer? _timer;
  String _snapshot = '';
  int _epoch = 0;

  void _settings() {
    if (_closed) return;
    final state = [
      library.windowsCatalog?.stale,
      library.gameCatalog?.stale,
      library.extraGames?.stale,
      library.gramGames?.stale,
      library.windowsCatalog?.current.revision,
      library.gameCatalog?.current.revision,
      library.extraGames?.current.revision,
      library.gramGames?.current.revision,
      library.github.connected,
      for (final p in library.projects)
        '${p.id}:${library.prefersDevelopment(p)}',
    ].join('|');
    if (_snapshot == state) return;
    _snapshot = state;
    _changed();
  }

  void _queue() {
    final busy = library.updates!.busy;
    if (busy == _busy) return;
    _busy = busy;
    _changed();
  }

  void _changed() {
    _epoch++;
    if (value) value = false;
    _timer?.cancel();
    if (_closed || !_active || _busy || library.projects.isEmpty) return;
    if (_checking) {
      _again = true;
      return;
    }
    _timer = Timer(const Duration(milliseconds: 400), _check);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final active = state == AppLifecycleState.resumed;
    if (_active == active) return;
    _active = active;
    _timer?.cancel();
    _epoch++;
    if (active) _changed();
  }

  Future<void> _check() async {
    if (_closed || !_active || _checking || _busy) return;
    final generation = _epoch;
    _checking = true;
    try {
      final rows = await _source.scan(
        refresh: true,
        automatic: () => !_closed && _active && !_busy && _epoch == generation,
      );
      if (_closed || generation != _epoch) return;
      // Only rows whose own channel and freshness checks passed are included.
      value = rows.any(
        (item) =>
            item.disabledReason == null &&
            item.installed.isNotEmpty &&
            item.version != item.installed,
      );
    } catch (_) {
      if (!_closed && generation == _epoch) value = false;
    } finally {
      _checking = false;
      if (!_closed && _active && !_busy) {
        if (_again || generation != _epoch) {
          _again = false;
          _changed();
        } else {
          // Each catalog independently enforces its own retry deadline.
          _timer = Timer(const Duration(minutes: 15), _check);
        }
      }
    }
  }

  @override
  void dispose() {
    _closed = true;
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    library.removeListener(_settings);
    library.updates?.removeListener(_queue);
    _source.dispose();
    super.dispose();
  }
}
