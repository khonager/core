import 'package:material_ui/material_ui.dart';

import '../data/library.dart';
import '../domain/project.dart';
import 'android_transfer.dart';

enum AppTone {
  neutral,
  transfer,
  available,
  building,
  failed;

  Color color(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return switch (this) {
      AppTone.neutral =>
        dark ? const Color(0xffc5c5c5) : const Color(0xff605f58),
      AppTone.transfer =>
        dark ? const Color(0xff8ec5ff) : const Color(0xff205ca5),
      AppTone.available =>
        dark ? const Color(0xff8adea4) : const Color(0xff27633e),
      AppTone.building =>
        dark ? const Color(0xffffb867) : const Color(0xff934600),
      AppTone.failed =>
        dark ? const Color(0xffff9f98) : const Color(0xffa52e29),
    };
  }

  static AppTone build(BuildStatus status) => switch (status) {
    BuildStatus.running => building,
    BuildStatus.failure => failed,
    BuildStatus.success => available,
    _ => neutral,
  };
}

class AppStatus {
  const AppStatus(this.tone, this.label, this.run);
  final AppTone tone;
  final String label;
  final BuildRun? run;

  // Keep an explicit channel. Otherwise use a single-package installation's
  // actual channel, including after a restart before the project is opened.
  static bool channel(Library lib, Project p) {
    if (!lib.device.android ||
        p.packageId == null ||
        p.devPackageId != null ||
        lib.preferences.get('release.development.${p.id}') is bool) {
      return lib.prefersDevelopment(p);
    }
    if (lib.installed[p.packageId] != null) return lib.androidChannel(p);
    return lib.prefersDevelopment(p);
  }

  static bool displayDevelopment(Library lib, Project p) {
    final job = lib.transfer(p);
    if (job != null &&
        const {'downloading', 'installing'}.contains(job['phase'])) {
      return identical(job, lib.downloads[lib.updateKey(p, true)]);
    }
    return channel(lib, p);
  }

  // GitHub returns newest first. Filter before deduplicating across branches.
  static BuildRun? current(Project p, ProjectState state, bool dev) {
    for (final r in state.recentRuns) {
      final path = (r.json['path'] as String? ?? '').split('/').last;
      final words = '${r.title} $path'
          .toLowerCase()
          .split(RegExp('[^a-z0-9]+'))
          .toSet();
      bool has(Set<String> terms) => terms.any(words.contains);
      final branch = r.branch.toLowerCase();
      final validation =
          (branch.startsWith('ci/') || branch.startsWith('qa/')) &&
          has(BuildTarget.android.keywords);
      if (!p.includesRun(r) ||
          has(const {
            'ios',
            'testflight',
            'windows',
            'macos',
            'linux',
            'web',
            'quality',
            'lint',
            'review',
            'diagnostics',
            'verify',
            'pages',
            'desktop',
          })) {
        continue;
      }
      if (!has(BuildTarget.android.keywords) && r.title != 'Core app') continue;
      if (!validation && has(const {'checks', 'ci', 'tests', 'test'})) continue;
      final explicitDev = has(const {
        'development',
        'dev',
        'unstable',
        'nightly',
        'beta',
      });
      final stable = has(const {'stable', 'production', 'prod'});
      if (explicitDev && stable) continue;
      if (dev !=
          (explicitDev ||
              (!stable && validation) ||
              (!stable &&
                  (branch == 'unstable' ||
                      branch == 'development' ||
                      branch == 'dev' ||
                      branch.contains('-dev.'))))) {
        continue;
      }
      if (!explicitDev &&
          !stable &&
          !validation &&
          branch.isNotEmpty &&
          !{
            'main',
            'master',
            'stable',
            'unstable',
            'dev',
            'development',
          }.contains(branch) &&
          !branch.startsWith('v') &&
          branch != p.distributionBranch) {
        continue;
      }
      if (!const {
        'queued',
        'requested',
        'waiting',
        'pending',
        'in_progress',
        'completed',
      }.contains(r.json['status'])) {
        return null;
      }
      return r;
    }
    return null;
  }

  bool get awaiting => label.startsWith('Build passed · Awaiting release');
  static AppStatus resolve(Library lib, Project p, bool dev) {
    final s = lib.states[p.id]!;
    final status = _resolve(lib, p, dev);
    if (status.tone == AppTone.transfer ||
        AndroidTransfer.read(lib.downloads[lib.updateKey(p, dev)]) != null) {
      return status;
    }
    final cached = status.tone == AppTone.available
        ? s.cachedReleases || s.releaseError != null
        : s.cachedRuns || s.buildError != null;
    if (!cached || s.checked == null) return status;
    final stamp = s.checked!.toLocal().toString().substring(0, 16);
    return AppStatus(
      status.tone,
      '${status.label} · Last synced $stamp',
      status.run,
    );
  }

  static AppStatus _resolve(Library lib, Project p, bool dev) {
    final s = lib.states[p.id]!;
    final data = lib.downloads[lib.updateKey(p, dev)];
    final transfer = AndroidTransfer.read(data);
    final installed =
        lib.installed[dev ? p.devPackageId ?? p.packageId : p.packageId];
    final fresh = s.releaseError == null && !s.cachedReleases;
    final age = s.checked == null
        ? null
        : DateTime.now().difference(s.checked!);
    final recent =
        age != null && !age.isNegative && age < const Duration(hours: 24);
    final offer = (fresh || recent) && p.packageId != null
        ? lib.androidOffer(p, dev, installed)
        : null;
    final latest = fresh || recent
        ? lib.compatibleReleases(p, dev).firstOrNull
        : null;
    final candidate = current(p, s, dev);
    final when = candidate?.completedAt ?? candidate?.startedAt;
    final obsolete =
        when != null &&
        latest != null &&
        latest.date.isAfter(when) &&
        candidate?.status == BuildStatus.failure;
    final run = ((s.cachedRuns || s.buildError != null) && !recent) || obsolete
        ? null
        : candidate;
    if (transfer != null) {
      final paused =
          data?['recovery'] == 'paused' ||
          data?['offline'] == true ||
          data?['recovery'] == 'offline' ||
          data?['needsAccess'] == true;
      return AppStatus(
        paused || data?['phase'] == 'ready'
            ? AppTone.neutral
            : AppTone.transfer,
        transfer.label,
        run,
      );
    }
    if (run != null &&
        (run.status == BuildStatus.running ||
            run.status == BuildStatus.failure)) {
      return AppStatus(AppTone.build(run.status), run.label, run);
    }
    if (run != null &&
        (run.status == BuildStatus.cancelled ||
            run.status == BuildStatus.unknown)) {
      return AppStatus(AppTone.neutral, run.label, run);
    }
    if (data?['phase'] == 'failed') {
      return AppStatus(AppTone.neutral, 'Download failed · Check details', run);
    }
    if (offer != null) {
      return AppStatus(
        AppTone.available,
        installed == null ? 'Available to install' : 'Update available',
        run,
      );
    }
    if (run?.status == BuildStatus.success &&
        when != null &&
        DateTime.now().difference(when).abs() < const Duration(hours: 24) &&
        (fresh || recent) &&
        (latest == null ||
            (when.isAfter(latest.date) &&
                candidate?.fullSha != latest.json['target_commitish'] &&
                when.difference(latest.date) > const Duration(minutes: 5)))) {
      return AppStatus(AppTone.neutral, 'Build passed · Awaiting release', run);
    }
    if (!fresh || s.cachedRuns || s.buildError != null) {
      return AppStatus(
        AppTone.neutral,
        'Status unavailable · Refresh to check',
        run,
      );
    }
    return AppStatus(
      AppTone.neutral,
      installed != null && latest?.version == installed
          ? 'Up to date'
          : 'No pending update confirmed',
      run,
    );
  }
}
