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

  static bool displayDevelopment(Library lib, Project p) {
    if (lib.preferences.get('release.development.${p.id}') is bool) {
      return lib.prefersDevelopment(p);
    }
    final job = lib.transfer(p);
    if (job != null &&
        const {'downloading', 'installing'}.contains(job['phase'])) {
      return identical(job, lib.downloads[lib.updateKey(p, true)]);
    }
    return lib.prefersDevelopment(p);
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
      if (!p.includesRun(r) ||
          has(const {
            'ios',
            'testflight',
            'windows',
            'macos',
            'linux',
            'web',
            'checks',
            'quality',
            'tests',
            'test',
            'lint',
            'review',
            'ci',
            'diagnostics',
            'verify',
            'pages',
            'desktop',
          })) {
        continue;
      }
      if (!has(BuildTarget.android.keywords) && r.title != 'Core app') continue;
      final branch = r.branch.toLowerCase();
      final explicitDev = has(const {
        'development',
        'dev',
        'unstable',
        'nightly',
        'beta',
      });
      final stable = has(const {'stable', 'production', 'prod'});
      final lab =
          p.id == 'trace' &&
          path == 'history-lab.yml' &&
          branch.startsWith('qa/');
      if (explicitDev && stable) continue;
      if (dev !=
          (explicitDev ||
              lab ||
              (!stable &&
                  (branch == 'unstable' ||
                      branch == 'development' ||
                      branch == 'dev' ||
                      branch.contains('-dev.'))))) {
        continue;
      }
      if (!explicitDev &&
          !stable &&
          !lab &&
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

  static AppStatus resolve(Library lib, Project p, bool dev) {
    final s = lib.states[p.id]!;
    final data = lib.downloads[lib.updateKey(p, dev)];
    final transfer = AndroidTransfer.read(data);
    final installed =
        lib.installed[dev ? p.devPackageId ?? p.packageId : p.packageId];
    final fresh = s.releaseError == null && !s.cachedReleases;
    final offer = fresh && p.packageId != null
        ? lib.androidOffer(p, dev, installed)
        : null;
    final latest = fresh ? lib.compatibleReleases(p, dev).firstOrNull : null;
    final candidate = current(p, s, dev);
    final when = candidate?.completedAt ?? candidate?.startedAt;
    final obsolete =
        when != null &&
        latest != null &&
        latest.date.isAfter(when) &&
        candidate?.status != BuildStatus.success;
    final run = s.cachedRuns || s.buildError != null || obsolete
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
    if (!fresh || s.cachedRuns || s.buildError != null) {
      return AppStatus(
        AppTone.neutral,
        'Status unavailable · Refresh to check',
        run,
      );
    }
    if (run?.status == BuildStatus.success && latest == null) {
      return AppStatus(
        AppTone.neutral,
        'Build passed · No compatible APK available',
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
