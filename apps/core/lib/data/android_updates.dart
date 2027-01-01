import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../domain/project.dart';
import '../ui/android_transfer.dart';
import 'library.dart';
import 'update_queue.dart';

/// Updates owns no APK files, background jobs, or automatic-install grants.
/// Android's existing worker and PackageInstaller remain authoritative.
class AndroidUpdates extends UpdateSource {
  AndroidUpdates(this.library);
  final Library library;
  final _targets = Expando<_Apk>();
  Project? projectFor(UpdateItem item) =>
      library.projects.where((p) => p.id == item.id).firstOrNull;

  ({String key, String job, AndroidTransfer transfer, String phase})? live(
    UpdateItem item,
  ) {
    final apk = _targets[item];
    if (apk == null || projectFor(item) != apk.project) return null;
    final row = library.downloads[apk.key];
    final job = row?['transferId'];
    final transfer = AndroidTransfer.read(row);
    if (row == null ||
        job is! String ||
        job.isEmpty ||
        transfer == null ||
        !apk.matches(row)) {
      return null;
    }
    return (
      key: apk.key,
      job: job,
      transfer: transfer,
      phase: row['phase'] as String,
    );
  }

  Iterable<UpdateItem> get ongoing sync* {
    for (final p in library.projects) {
      if (AndroidTransfer.read(
            library.downloads[library.updateKey(p, _channel(p))],
          ) ==
          null) {
        continue;
      }
      final apk = _pick(p);
      if (apk == null) continue;
      final item = _item(apk);
      if (live(item) != null) yield item;
    }
  }

  bool completed(UpdateItem item) {
    final apk = _targets[item];
    if (apk == null) return false;
    final installed = library.installed[apk.pkg];
    return installed != null &&
        (compareAvailableVersion(installed, apk.version) ?? 1) <= 0;
  }

  bool _closed = false;
  @override
  String? warning;

  @override
  void dispose() => _closed = true;

  bool _channel(Project p) {
    final saved = library.preferences.get('release.development.${p.id}');
    if (saved is bool) return saved;
    final stable = library.installed[p.packageId];
    if (p.devPackageId != null && p.devPackageId != p.packageId) {
      return stable == null && library.installed[p.devPackageId] != null;
    }
    return library.prefersDevelopment(p) ||
        p.distributionDev ||
        (stable?.split('+').first.contains('-') ?? false);
  }

  String? _package(Project p) =>
      _channel(p) ? p.devPackageId ?? p.packageId : p.packageId;

  @override
  Future<List<UpdateItem>> scan({required bool refresh}) async {
    warning = null;
    if (!library.device.android || _closed) return [];
    await library.pollDevice(statusOnly: true);
    final items = <UpdateItem>[];
    for (final p in library.projects) {
      if (_closed) break;
      if (library.installed[_package(p)] == null) continue;
      final cached = _pick(p);
      if (cached != null && live(_item(cached)) != null) {
        items.add(_item(cached));
        continue;
      }
      if (refresh) {
        await library.refreshProject(p, force: true, releasesOnly: true);
      }
      if (_closed) break;
      if (library.states[p.id]?.loading != false ||
          library.states[p.id]?.releaseError != null ||
          library.installIdentity(p, _channel(p)) == null) {
        warning = 'Some apps could not be checked. Reconnect and refresh.';
        continue;
      }
      final apk = _pick(p);
      if (apk == null) continue;
      items.add(_item(apk));
    }
    return items;
  }

  // Never turn a manual version selection into a different update.
  UpdateItem? forDetails(
    Project p,
    bool dev,
    Release release,
    Map<String, dynamic> asset,
  ) {
    final apk = _pick(p);
    if (apk == null ||
        apk.dev != dev ||
        apk.tag != release.tag ||
        apk.version != release.version ||
        apk.asset['url'] != asset['url'] ||
        apk.asset['size'] != asset['size'] ||
        apk.asset['digest'] != asset['digest']) {
      return null;
    }
    return _item(apk);
  }

  UpdateItem _item(_Apk apk) {
    final p = apk.project;
    final busy = _conflict(apk, library.downloads[apk.key]);
    final item = UpdateItem(
      id: p.id,
      title: p.name,
      icon: p.icon,
      development: apk.dev,
      installed: apk.installed,
      version: apk.version,
      self: p.id == 'core',
      bytes: apk.asset['size'],
      binding: apk.binding,
      disabledReason: busy,
      apply: (run) => _apply(apk, run),
    );
    _targets[item] = apk;
    return item;
  }

  _Apk? _pick(Project p) {
    final dev = _channel(p);
    final pkg = _package(p);
    final installed = library.installed[pkg];
    final identity = library.installIdentity(p, dev);
    if (pkg == null ||
        installed == null ||
        identity == null ||
        !library.projects.contains(p) ||
        library.states[p.id]?.loading != false ||
        library.states[p.id]?.releaseError != null) {
      return null;
    }
    Release? best;
    for (final r in library.compatibleReleases(p, dev)) {
      final version = r.version;
      if (r.json['draft'] == true ||
          !p.includesRelease(r) ||
          version == null ||
          (compareAvailableVersion(best?.version ?? installed, version) ?? 0) <=
              0) {
        continue;
      }
      best = r;
    }
    if (best == null) return null;
    final asset = library.downloadApks(best, project: p).singleOrNull;
    if (asset == null) return null;
    final id = asset['id'], size = asset['size'], digest = asset['digest'];
    if (id is! int ||
        id <= 0 ||
        size is! int ||
        size <= 0 ||
        (asset['state'] != null && asset['state'] != 'uploaded') ||
        digest is! String ||
        !RegExp(r'^sha256:[0-9a-f]{64}$').hasMatch(digest) ||
        asset['url'] !=
            'https://api.github.com/repos/${p.repository}/releases/assets/$id' ||
        asset['browser_download_url'] !=
            '${p.githubUrl}/releases/download/${best.tag}/${asset['name']}') {
      return null;
    }
    return _Apk(
      p,
      dev,
      library.updateKey(p, dev),
      pkg,
      installed,
      identity,
      best.tag,
      best.version!,
      Map.unmodifiable(asset),
    );
  }

  String? _conflict(_Apk apk, Map<String, dynamic>? row) {
    if (row?['phase'] == 'installing' ||
        library.preferences.getBool('autoUpdate.pending.${apk.key}') == true) {
      return 'Finish the current update in Android.';
    }
    if (AndroidTransfer.read(row) != null && !apk.matches(row!)) {
      return 'Review the other download in Library.';
    }
    for (final entry in library.downloads.entries) {
      if (entry.key == apk.key || AndroidTransfer.read(entry.value) == null) {
        continue;
      }
      if (entry.value['phase'] == 'installing' ||
          apk.project.id == 'core' ||
          (entry.key == library.updateKey(apk.project, !apk.dev) &&
              (apk.project.devPackageId ?? apk.project.packageId) ==
                  apk.project.packageId)) {
        return 'Finish the other Android update first.';
      }
    }
    return null;
  }

  Future<Map<String, dynamic>> _check(_Apk apk, UpdateRun run) async {
    await library.pollDevice(statusOnly: true);
    final row = await library.device.status(apk.key, apk.pkg);
    run.check();
    if (_closed ||
        row['identity'] != apk.identity ||
        row['version'] != apk.installed ||
        _pick(apk.project)?.binding != apk.binding) {
      throw _changed;
    }
    final busy = _conflict(apk, row);
    if (busy != null) throw UpdateFailure(busy);
    return row;
  }

  static const _changed = UpdateFailure(
    'This update changed. Refresh and try again.',
  );

  Future<UpdateResult> _apply(_Apk apk, UpdateRun run) async {
    try {
      var row = await _check(apk, run);
      String? job = row['transferId'];
      if (row['phase'] == 'none' || row['phase'] == 'failed') {
        run.report('Preparing download…', cancel: () {});
        final url = await library.apkDownloadUrl(apk.asset);
        row = await _check(apk, run);
        if (row['phase'] != 'none' && row['phase'] != 'failed') throw _changed;
        job = await library.device.download(
          apk.key,
          apk.asset['name'],
          url,
          apk.pkg,
          asset: apk.asset,
          releaseTag: apk.tag,
        );
        await library.pollDevice();
      } else if (row['phase'] == 'downloading' &&
          AndroidTransfer.read(row)?.recover != null &&
          library.downloads[apk.key]?['transferId'] == job) {
        // Only an explicit Update / Retry resumes a paused job, once per tap.
        await library.resumeDownload(apk.key);
      }
      if (job == null || job.isEmpty) throw _changed;
      final elapsed = Stopwatch()..start();
      Duration? submitted;
      while (!_closed) {
        row = await library.device.status(apk.key, apk.pkg);
        if (run.cancelled &&
            row['phase'] == 'downloading' &&
            row['transferId'] == job &&
            apk.matches(row)) {
          await library.cancelDownload(apk.key);
        }
        run.check();
        if (row['identity'] != apk.identity ||
            row['version'] != apk.installed) {
          final identity = row['identity'];
          if (identity is String &&
              row['version'] == apk.version &&
              await library.device.installedDigest(apk.pkg, identity) ==
                  apk.asset['digest']) {
            return UpdateResult.installed;
          }
          throw _changed;
        }
        if (row['phase'] == 'failed') {
          throw const UpdateFailure('Download failed. Reconnect and retry.');
        }
        if (row['transferId'] != job || !apk.matches(row)) throw _changed;
        final transfer = AndroidTransfer.read(row);
        if (transfer == null) throw _changed;
        if (row['phase'] == 'ready') {
          if (submitted != null) {
            throw const UpdateFailure(
              'Android did not finish installing. Check the app and retry.',
            );
          }
          run.report('Checking download…');
          if (WidgetsBinding.instance.lifecycleState !=
                  AppLifecycleState.resumed &&
              !await run.waitForReview(
                'Ready to install in Android',
                'Install',
              )) {
            return UpdateResult.skipped;
          }
          row = await _check(apk, run);
          if (row['phase'] != 'ready' ||
              row['transferId'] != job ||
              !apk.matches(row)) {
            throw _changed;
          }
          // This is the normal install channel with an extra native job guard.
          // It cannot suppress OS consent or override signer or version checks.
          run.report('Opening Android installer…');
          await library.device.installAutomatic(apk.key, job);
          submitted = elapsed.elapsed;
          continue;
        }
        if (row['phase'] == 'installing') {
          run.report(transfer.label);
          submitted ??= elapsed.elapsed;
          if (elapsed.elapsed - submitted > const Duration(minutes: 3)) {
            throw const UpdateFailure(
              'Finish in Android, then refresh Updates.',
            );
          }
        } else {
          if (submitted != null) throw _changed;
          run.report(
            transfer.label,
            progress: transfer.progress,
            cancel: () {},
          );
          final cached = library.downloads[apk.key];
          if (cached?['transferId'] == job && cached?['needsAccess'] == true) {
            throw const UpdateFailure(
              'Reconnect GitHub in Library, then retry.',
            );
          }
          if (elapsed.elapsed > const Duration(minutes: 30) ||
              (elapsed.elapsed > const Duration(seconds: 5) &&
                  (row['recovery'] == 'paused' ||
                      row['offline'] == true ||
                      (cached?['transferId'] == job &&
                          cached?['recovery'] == 'paused')))) {
            throw const UpdateFailure(
              'Download paused. Reconnect and retry to resume.',
            );
          }
        }
        if (!run.cancelled) {
          await Future<void>.delayed(const Duration(seconds: 1));
        }
      }
      return UpdateResult.skipped;
    } on PlatformException catch (e) {
      throw UpdateFailure(switch (e.code) {
        'signing' || 'downgrade' =>
          'Android cannot safely replace this app. Keep your current copy.',
        'permission' => 'Allow Core to install apps in Android, then retry.',
        _ => 'Android could not finish this update. Check the app and retry.',
      });
    } finally {
      if (!_closed) await library.pollDevice();
    }
  }
}

class _Apk {
  const _Apk(
    this.project,
    this.dev,
    this.key,
    this.pkg,
    this.installed,
    this.identity,
    this.tag,
    this.version,
    this.asset,
  );
  final Project project;
  final bool dev;
  final String key, pkg, installed, identity, tag, version;
  final Map<String, dynamic> asset;

  String get binding => jsonEncode([
    key,
    pkg,
    identity,
    installed,
    tag,
    version,
    asset['url'],
    asset['browser_download_url'],
    asset['size'],
    asset['digest'],
  ]);

  bool matches(Map<String, dynamic> row) =>
      row['releaseTag'] == tag &&
      row['targetDigest'] == asset['digest'] &&
      row['assetApi'] == asset['url'];
}
