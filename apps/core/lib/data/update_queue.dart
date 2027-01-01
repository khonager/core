import 'dart:async';

import 'package:flutter/foundation.dart';

abstract class UpdateSource {
  Future<List<UpdateItem>> scan({required bool refresh});
  String? get warning => null;
  String? get advisory => null;
  void dispose() {}
}

enum UpdateResult { installed, restart, pending, skipped }

enum UpdateStage {
  ready,
  queued,
  active,
  review,
  failed,
  cancelled,
  pending,
  restart,
  done,
}

class UpdateFailure implements Exception {
  const UpdateFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

class _Cancelled implements Exception {
  const _Cancelled();
}

class UpdateItem {
  const UpdateItem({
    required this.id,
    required this.title,
    required this.installed,
    required this.version,
    required this.development,
    required this.binding,
    required this.apply,
    this.self = false,
    this.bytes,
    this.icon,
    this.disabledReason,
  });
  final String id, title, installed, version, binding;
  final String? icon, disabledReason;
  final bool development, self;
  final int? bytes;
  final Future<UpdateResult> Function(UpdateRun run) apply;
}

class UpdateRow {
  UpdateRow(this.item);
  final UpdateItem item;
  UpdateStage stage = UpdateStage.ready;
  String? message;
  double? progress;
  bool get owned =>
      stage == UpdateStage.active ||
      stage == UpdateStage.review ||
      stage == UpdateStage.queued;
  String? get label {
    final status = item.disabledReason ?? message;
    if (status == null || progress == null || status.endsWith('%')) {
      return status;
    }
    return '$status ${(progress! * 100).floor()}%';
  }

  bool get eligible =>
      item.disabledReason == null &&
      (stage == UpdateStage.ready ||
          stage == UpdateStage.failed ||
          stage == UpdateStage.cancelled);
}

typedef Review =
    Future<bool> Function(String title, String message, String action);

/// Cancellation is only offered at interruptible points in the native pipeline.
/// An installer already holding a commit is always allowed to report its result.
class UpdateRun {
  UpdateRun({
    required Review confirm,
    required void Function(String, double?) notify,
  }) : _confirm = confirm,
       _notify = notify;
  final Review _confirm;
  final void Function(String, double?) _notify;
  bool _cancelled = false, _finished = false;
  bool get cancelled => _cancelled;
  bool get canCancel =>
      !_finished && !cancelled && (_cancel != null || _review != null);
  void Function()? _cancel;
  Completer<bool>? _review;
  String? reviewAction;
  void check() {
    if (cancelled || _finished) throw const _Cancelled();
  }

  void report(String message, {double? progress, void Function()? cancel}) {
    if (_finished || cancelled || _review != null) return;
    _cancel = cancel;
    _notify(message, progress?.clamp(0.0, 1.0));
  }

  Future<bool> confirm(String title, String message, String action) async {
    check();
    report(message);
    final response = await _confirm(title, message, action);
    check();
    return response;
  }

  Future<bool> waitForReview(String message, String action) async {
    check();
    if (_review != null) throw StateError('Already awaiting confirmation');
    _cancel = null;
    final result = _review = Completer<bool>();
    reviewAction = action;
    _notify(message, null);
    final ok = await result.future;
    _review = null;
    reviewAction = null;
    if (!cancelled && !_finished) report('Checking installation…');
    return ok && !cancelled && !_finished;
  }

  void approve() {
    if (_review?.isCompleted == false) _review!.complete(true);
  }

  void cancel() {
    if (!canCancel) return;
    _cancelled = true;
    if (_review?.isCompleted == false) _review!.complete(false);
    _cancel?.call();
  }

  void _finish() {
    _finished = true;
    if (_review?.isCompleted == false) _review!.complete(false);
    _cancel = null;
  }
}

class UpdateQueue extends ChangeNotifier {
  UpdateQueue(this.source, this.review, {this.allowAppend = false});
  final bool allowAppend;
  bool get canSchedule => !_closed && !scanning && (!running || allowAppend);
  bool get canStartAll => canSchedule && rows.any(_forAll);
  bool _forAll(UpdateRow row) =>
      row.eligible && (!running || row.stage == UpdateStage.ready);
  final Set<UpdateRow> _batch = {};
  final UpdateSource source;
  final Review review;
  List<UpdateRow> rows = [];
  String? warning;
  bool scanning = false, running = false, _closed = false;
  bool get busy => scanning || running;
  int get count => rows.where((r) => r.eligible).length;
  UpdateRun? current;
  UpdateRow? active;
  UpdateRow? operation(String id) =>
      rows.where((r) => r.item.id == id && r.owned).firstOrNull;

  // A detail page supplies the exact offer it displayed. The source must
  // revalidate its binding again before accessing the native installer.
  Future<void> submit(
    UpdateItem item, {
    Iterable<UpdateItem> available = const [],
  }) async {
    if (busy || _closed || item.disabledReason != null) return;
    final row = UpdateRow(item);
    rows = [
      for (final r in rows)
        if (r.item.id != item.id) r,
      row,
    ];
    if (allowAppend) {
      final ids = rows.map((r) => r.item.id).toSet();
      for (final other in available) {
        if (ids.add(other.id)) rows.add(UpdateRow(other));
      }
      rows.sort(
        (a, b) => a.item.self == b.item.self
            ? a.item.title.compareTo(b.item.title)
            : a.item.self
            ? 1
            : -1,
      );
    }
    await start(row);
  }

  void _changed() {
    if (!_closed) notifyListeners();
  }

  Future<void> scan({bool refresh = true}) async {
    if (_closed || busy) return;
    scanning = true;
    warning = null;
    _changed();
    try {
      final fresh = await source.scan(refresh: refresh);
      if (_closed) return;
      final ids = <String>{};
      final results = <UpdateRow>[];
      for (final item in fresh) {
        if (!ids.add(item.id) ||
            item.installed.isEmpty ||
            item.binding.isEmpty ||
            item.version.isEmpty ||
            item.version == item.installed) {
          continue;
        }
        final row = UpdateRow(item);
        final prior = rows
            .where(
              (r) => r.item.id == item.id && r.item.binding == item.binding,
            )
            .firstOrNull;
        if (prior != null &&
            const {
              UpdateStage.cancelled,
              UpdateStage.failed,
              UpdateStage.restart,
              UpdateStage.pending,
            }.contains(prior.stage)) {
          row.stage = prior.stage;
          row.message = prior.message;
        }
        results.add(row);
      }
      results.sort(
        (a, b) => a.item.self != b.item.self
            ? a.item.self
                  ? 1
                  : -1
            : a.item.title.toLowerCase().compareTo(b.item.title.toLowerCase()),
      );
      rows = results;
      warning = source.warning;
    } catch (_) {
      warning = 'Could not check for updates. Reconnect and try again.';
    } finally {
      scanning = false;
      _changed();
    }
  }

  Future<void> start([UpdateRow? only]) async {
    if (!canSchedule) return;
    final jobs = rows
        .where(
          (r) => only == null ? _forAll(r) : r.eligible && identical(r, only),
        )
        .toList();
    if (jobs.isEmpty) return;
    final joining = running;
    running = true;
    _batch.addAll(jobs);
    for (final row in jobs) {
      row.stage = UpdateStage.queued;
      row.message = 'Queued';
      row.progress = null;
    }
    _changed();
    if (joining) return;
    try {
      // Re-evaluate after every await. A staged Core update activates only
      // on restart, so approved games can safely follow it in this process.
      while (!_closed) {
        final waiting = _batch.where((r) => r.stage == UpdateStage.queued);
        final row =
            waiting.where((r) => !r.item.self).firstOrNull ??
            waiting.firstOrNull;
        if (row == null) break;
        if (row.item.self &&
            _batch.any((r) => !r.item.self && r.stage != UpdateStage.done)) {
          row.stage = UpdateStage.ready;
          row.message = 'Finish the other updates first.';
          continue;
        }
        active = row;
        row.stage = UpdateStage.active;
        row.message = 'Checking…';
        final run = current = UpdateRun(
          confirm: review,
          notify: (message, progress) {
            row.message = message;
            row.progress = progress;
            row.stage = current?.reviewAction == null
                ? UpdateStage.active
                : UpdateStage.review;
            _changed();
          },
        );
        _changed();
        try {
          final result = await row.item.apply(run);
          if (run.cancelled &&
              result != UpdateResult.installed &&
              result != UpdateResult.restart) {
            throw const _Cancelled();
          }
          row.stage = switch (result) {
            UpdateResult.installed => UpdateStage.done,
            UpdateResult.restart => UpdateStage.restart,
            UpdateResult.pending => UpdateStage.pending,
            UpdateResult.skipped => UpdateStage.cancelled,
          };
          row.message = switch (result) {
            UpdateResult.installed => 'Updated',
            UpdateResult.restart => 'Ready on restart',
            UpdateResult.pending => 'Check installation on this device',
            UpdateResult.skipped => 'Skipped',
          };
        } catch (e) {
          final stopped = run.cancelled || e is _Cancelled;
          row.stage = stopped ? UpdateStage.cancelled : UpdateStage.failed;
          row.message = stopped
              ? 'Cancelled'
              : e is UpdateFailure
              ? e.message
              : 'Update failed. Reconnect and retry.';
        } finally {
          run._finish();
          current = null;
          active = null;
          row.progress = null;
          _changed();
        }
      }
    } finally {
      _batch.clear();
      running = false;
      _changed();
    }
  }

  void cancel(UpdateRow row) {
    if (identical(row, active)) {
      if (current?.canCancel != true) return;
      current!.cancel();
      row.message = 'Cancelling…';
    } else if (row.stage == UpdateStage.queued) {
      row.stage = UpdateStage.cancelled;
      row.message = 'Cancelled';
    }
    _changed();
  }

  void cancelAll() {
    for (final row in rows) {
      cancel(row);
    }
  }

  @override
  void dispose() {
    _closed = true;
    current?.cancel();
    current?._finish();
    source.dispose();
    super.dispose();
  }
}

String updateSize(int bytes) {
  if (bytes < 1000000) return '${(bytes / 1000).ceil()} KB';
  if (bytes < 1000000000) return '${(bytes / 1000000).ceil()} MB';
  return '${(bytes / 1000000000).toStringAsFixed(1)} GB';
}
