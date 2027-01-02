import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../domain/project.dart';
import '../domain/game_delivery.dart';
import '../platform/device.dart';
import 'game_catalog.dart';
import 'update_queue.dart';
import 'github.dart';
import 'github_auth.dart';
import 'github_device_flow.dart';
import 'linux_download.dart' show LinuxBuild;

class Library extends ChangeNotifier {
  Library({
    required this.preferences,
    required this.github,
    required this.device,
    GitHubAuth? auth,
    this.gameCatalog,
    this.extraGames,
    this.gramGames,
    this.shadowGames,
    this.windowsCatalog,
  }) : auth =
           auth ??
           (device.linux
               ? GitHubDeviceFlow(client: github.client)
               : GitHubAuth(client: github.client));

  final GameCatalog? gameCatalog, extraGames, gramGames, shadowGames;
  GameCatalog? gameFeedFor(String id) =>
      id == 'shadow-strike-arena' && device.linux && shadowGames != null
      ? shadowGames
      : id == 'gram'
      ? gramGames
      : id == 'glowferry'
      ? extraGames
      : gameCatalog;
  final WindowsCatalog? windowsCatalog;
  // App lifetime. Popping a route must never stop a user-approved update.
  UpdateQueue? updates;

  // Public games start anonymously and share only the HTTP transport.
  late final publicGitHub = GitHub(client: github.client);
  GitHub releaseSource(Project project) =>
      project.distribution != null || project.linuxX64?['private'] == false
      ? publicGitHub
      : github;
  // Only phone-approved GitHub App credentials may retry Core metadata.
  // Public downloads remain anonymous, even when the account has access.
  Future<GitHub?> coreQuota() async {
    if (!device.linux ||
        auth is! GitHubDeviceFlow ||
        _credentials?.token.startsWith('ghu_') != true) {
      return null;
    }
    await ensureAuth();
    return github.connected && _credentials?.token.startsWith('ghu_') == true
        ? github
        : null;
  }

  final SharedPreferences preferences;
  final GitHub github;
  final Device device;
  final GitHubAuth auth;
  GitHubCredentials? _credentials;
  List<Project> projects = [];
  final states = <String, ProjectState>{};
  final downloads = <String, Map<String, dynamic>>{};
  final _digests = <String, Future<String?>>{};
  final _identities = <String, String>{};
  final installed = <String, String>{};
  final autoUpdateErrors = <String, String>{};
  List<String> _supportedAbis = [];
  int? _androidApi;
  List<ProjectCommit> commits = [];
  final commitsErrors = <String, String>{};
  final commitsLoading = <String>{};
  final commitsHasMore = <String, bool>{};
  final _commitPages = <String, int>{};
  String? refreshNotice;
  String? error, deviceError;
  bool refreshing = false, _disposed = false;
  Completer<void>? _polling;
  Timer? _timer;
  // A commit can finish after Android reports cancellation or loses a callback.
  final _settling = <String, (String, int)>{};
  void changed() {
    if (!_disposed) notifyListeners();
  }

  Future<void> init() async {
    if (device.windowsX64) {
      gameCatalog?.addListener(changed);
      extraGames?.addListener(changed);
      unawaited(extraGames?.refresh());
      windowsCatalog?.addListener(changed);
      unawaited(windowsCatalog?.refresh());
      unawaited(gameCatalog?.refresh());
    }
    try {
      final data =
          jsonDecode(await rootBundle.loadString('assets/catalog.json'))
              as List;
      projects = data
          .cast<Map<String, dynamic>>()
          .map(Project.fromJson)
          .map(
            (p) => device.host == TargetPlatform.windows
                ? p.windowsReleaseProject
                : device.linux
                ? p.linuxLibraryProject
                : p,
          )
          .toList();
      for (final p in projects) {
        final state = states[p.id] = ProjectState();
        try {
          final cache = jsonDecode(
            preferences.getString('cache.v1.${p.id}') ?? '{}',
          );
          state.cachedReleases = true;
          state.cachedRuns = true;
          state.releases = _deviceReleases(
            p,
            parseReleases(cache['releases'] as List? ?? [], project: p),
          );
          state.recentRuns = (cache['runs'] as List? ?? [])
              .cast<Map<String, dynamic>>()
              .map(BuildRun.new)
              .where(p.includesRun)
              .toList();
          state.checked = DateTime.tryParse(cache['checked'] as String? ?? '');
        } catch (_) {
          /* An invalid cache must never prevent the catalog opening. */
        }
      }
      try {
        final saved =
            jsonDecode(preferences.getString('commits.cache.v2') ?? '{}')
                as Map<String, dynamic>;
        final byId = {for (final p in projects) p.id: p};
        commits = (saved['entries'] as List? ?? [])
            .cast<Map<String, dynamic>>()
            .where((entry) {
              final project = byId[entry['projectId']];
              return project != null &&
                  (project.distributionSha == null ||
                      project.distributionSha == entry['commit']?['sha']);
            })
            .map(
              (entry) => ProjectCommit(
                project: byId[entry['projectId']]!,
                json: entry['commit'] as Map<String, dynamic>,
                dev: entry['dev'] == true,
              ),
            )
            .toList();
      } catch (_) {
        // A damaged feed cache should not stop the catalog opening.
      }
      try {
        final saved = await device.readGitHubAuth();
        if (saved != null) {
          _credentials = GitHubCredentials.fromJson(
            jsonDecode(saved) as Map<String, dynamic>,
          );
          github.token = _credentials!.token;
        } else {
          github.token = await device.readToken();
        }
      } catch (_) {
        deviceError =
            'Saved GitHub access could not be read. Reconnect from project details.';
      }
      final retryAt = preferences.getInt('github.rateLimitUntil');
      if (retryAt != null) {
        github.restoreRateLimit(DateTime.fromMillisecondsSinceEpoch(retryAt));
      }
      final budgetReset = preferences.getInt('github.budgetReset');
      github.restoreBudget(
        preferences.getInt('github.budgetRemaining'),
        budgetReset == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(budgetReset),
      );
      _supportedAbis = await device.supportedAbis();
      _androidApi = await device.androidApi();
      changed();
      await pollDevice();
      // A private Windows game needs a verified release before its card
      // can appear in Supported. Public launches stay anonymous.
      if (device.windowsX64 && github.connected) {
        unawaited(_discoverWindowsGram());
      }
      unawaited(checkEnabledUpdates());
      _timer = Timer.periodic(const Duration(seconds: 2), (_) {
        final settling = _settling.values.any((v) => v.$2 > 0);
        if (settling) {
          _settling.updateAll((_, v) => (v.$1, v.$2 - 1));
        }
        if (settling ||
            _unread.isNotEmpty ||
            downloads.values.any(
              (d) => d['phase'] == 'downloading' || d['phase'] == 'installing',
            )) {
          pollDevice(activeOnly: true);
        }
      });
      // Metadata is loaded when a project is opened. Refreshing every
      // repository on launch consumes most of GitHub's anonymous allowance.
    } catch (_) {
      error = 'The catalog could not be loaded. Restart Core to retry.';
      changed();
    }
  }

  bool _needsWindowsAccess(Project p) =>
      device.windows &&
      !github.connected &&
      (p.repository == 'khonager/gram' || p.repository == 'khonager/Riverfold');

  // Resolve just the pinned release. No Actions access or manual refresh
  // is needed on first launch with an existing GitHub connection.
  Future<void> _discoverWindowsGram() async {
    final project = projects
        .where((p) => p.id == 'gram' && p.repository == 'khonager/gram')
        .firstOrNull;
    if (project == null || github.rateLimited || _disposed) return;
    final state = states[project.id]!;
    if (state.loading ||
        LinuxBuild.gram(project, state.releases, windows: true) != null) {
      return;
    }
    state.loading = true;
    try {
      await ensureAuth();
      if (_disposed || !github.connected) return;
      const tag = 'native-v0.1.1';
      final entry = await github.get(
        '/repos/${project.repository}/releases/tags/$tag',
      );
      final releases = parseReleases([entry], project: project);
      if (_disposed ||
          !github.connected ||
          LinuxBuild.gram(project, releases, windows: true) == null) {
        return;
      }
      state.releases = [
        ...releases,
        ...state.releases.where((r) => r.tag != tag),
      ];
      state.releaseError = null;
    } catch (_) {
      // Discovery is optional. Keep offline launches and cached history.
    } finally {
      state.loading = false;
      changed();
    }
  }

  Future<void> refresh() =>
      refreshing ? pollDevice() : _refresh(automatic: false);

  Future<void> _refresh({required bool automatic}) async {
    if (refreshing) return;
    if (device.windowsX64) {
      unawaited(gameCatalog?.refresh(force: !automatic));
      unawaited(extraGames?.refresh(force: !automatic));
      unawaited(windowsCatalog?.refresh(force: !automatic));
    }
    refreshing = true;
    refreshNotice = null;
    changed();
    await pollDevice();
    for (final project in projects) {
      if (github.rateLimited) {
        final state = states[project.id]!;
        state.releaseError = github.rateLimitMessage;
        state.buildError = github.rateLimitMessage;
        continue;
      }
      if (github.lowBudget) {
        refreshNotice =
            'GitHub requests are running low. Open an app to update its details.';
        break;
      }
      await refreshProject(project, automatic: automatic);
    }
    refreshing = false;
    changed();
  }

  String commitKey(Project p, bool dev) =>
      '${p.activityKey}:${dev ? 'dev' : 'stable'}';

  Future<void> refreshCommits(
    Project p, {
    bool dev = false,
    bool automatic = true,
    bool loadMore = false,
  }) async {
    if (_needsWindowsAccess(p)) return;
    final state = states[p.id];
    final ref = dev ? state?.latest(true)?.tag : null;
    if (dev && ref == null) return;
    final key = commitKey(p, dev);
    if (commitsLoading.contains(key)) return;
    if (github.rateLimited) {
      commitsErrors[key] = github.rateLimitMessage;
      changed();
      return;
    }
    final existing = commits
        .where(
          (entry) =>
              entry.project.activityKey == p.activityKey && entry.dev == dev,
        )
        .toList();
    if (loadMore && (existing.isEmpty || commitsHasMore[key] == false)) return;
    final attemptKey = 'commits.refresh.v2.$key';
    final previous = preferences.getInt(attemptKey);
    final interval = dev
        ? const Duration(minutes: 5)
        : const Duration(minutes: 30);
    if (automatic &&
        !loadMore &&
        previous != null &&
        DateTime.now().difference(
              DateTime.fromMillisecondsSinceEpoch(previous),
            ) <
            interval) {
      return;
    }
    commitsLoading.add(key);
    changed();
    try {
      if (!loadMore) {
        await preferences.setInt(
          attemptKey,
          DateTime.now().millisecondsSinceEpoch,
        );
      }
      final page = loadMore
          ? (_commitPages[key] ?? (existing.length / 5).ceil()) + 1
          : 1;
      final fetched = await github.commits(
        p,
        ref: ref,
        dev: dev,
        page: page,
        revalidate: !automatic,
      );
      if (!identical(state, states[p.id])) {
        commitsLoading.remove(key);
        return;
      }
      _commitPages[key] = page;
      commitsHasMore[key] = fetched.length == 5;
      commits =
          [
              ...commits.where(
                (entry) =>
                    loadMore ||
                    entry.project.activityKey != p.activityKey ||
                    entry.dev != dev,
              ),
              ...fetched,
            ].fold<List<ProjectCommit>>([], (result, entry) {
              if (!result.any(
                (other) =>
                    other.project.activityKey == entry.project.activityKey &&
                    other.dev == entry.dev &&
                    other.json['sha'] == entry.json['sha'],
              )) {
                result.add(entry);
              }
              return result;
            })
            ..sort((a, b) => b.date.compareTo(a.date));
      try {
        await preferences.setString(
          'commits.cache.v2',
          jsonEncode({
            'entries': [
              for (final entry in commits)
                {
                  'projectId': entry.project.id,
                  'dev': entry.dev,
                  'commit': entry.json,
                },
            ],
          }),
        );
      } catch (_) {
        // Live commits remain visible if local storage fails.
      }
      commitsErrors.remove(key);
    } catch (e) {
      if (identical(state, states[p.id])) commitsErrors[key] = _message(e);
    }
    commitsLoading.remove(key);
    await _saveBudget();
    changed();
  }

  Future<void> _saveBudget() async {
    if (github.connected ||
        github.remaining == null ||
        github.windowResetsAt == null) {
      return;
    }
    try {
      await preferences.setInt('github.budgetRemaining', github.remaining!);
      await preferences.setInt(
        'github.budgetReset',
        github.windowResetsAt!.millisecondsSinceEpoch,
      );
    } catch (_) {
      // Saved quota is advisory; current network data remains usable.
    }
  }

  final _historicalJobs = <int, List<BuildJob>>{};
  final _historicalBuilds = <String, (BuildRun?, List<BuildJob>)>{};

  Future<void> loadBuildDetails(
    Project p,
    BuildRun run, {
    bool force = false,
  }) async {
    if (_needsWindowsAccess(p)) return;
    final state = states[p.id]!;
    if (state.buildDetailsLoading.contains(run.id) ||
        (!force &&
            (state.buildDetails.containsKey(run.id) ||
                state.buildDetailsErrors.containsKey(run.id)))) {
      return;
    }
    if (github.rateLimited) {
      state.buildDetailsErrors[run.id] = github.rateLimitMessage;
      changed();
      return;
    }
    state.buildDetailsLoading.add(run.id);
    changed();
    try {
      final jobs = await github.jobs(p, run);
      List<BuildJob> previousJobs = [];
      BuildRun? previousRun;
      try {
        final key = '${p.repository}:${run.id}';
        final cached = _historicalBuilds[key];
        if (cached != null) {
          previousRun = cached.$1;
          previousJobs = cached.$2;
        } else {
          previousRun = await github.previousSuccessfulRun(p, run);
          if (previousRun != null) {
            previousJobs =
                _historicalJobs[previousRun.id] ??
                await github.jobs(p, previousRun);
            _historicalJobs[previousRun.id] = previousJobs;
          }
          _historicalBuilds[key] = (previousRun, previousJobs);
        }
      } catch (_) {
        // Current step information remains useful without an estimate.
      }
      state.buildDetails[run.id] = BuildDetails(
        jobs: jobs,
        previousJobs: previousJobs,
        previousRun: previousRun,
      );
      state.buildDetailsErrors.remove(run.id);
    } catch (e) {
      state.buildDetailsErrors[run.id] = _message(e);
    } finally {
      state.buildDetailsLoading.remove(run.id);
      await _saveBudget();
      changed();
    }
  }

  Future<void> refreshBuilds(Project p, {bool automatic = false}) async {
    if (_needsWindowsAccess(p)) return;
    final state = states[p.id]!;
    if (github.rateLimited) {
      state.buildError = github.rateLimitMessage;
      changed();
      return;
    }
    try {
      state.recentRuns = await github.runs(p, revalidate: !automatic);
      state.cachedRuns = false;
      state.buildError = null;
      changed();
      await refreshBuildDetails(p);
    } catch (e) {
      state.buildError = _message(e);
      changed();
    } finally {
      await _saveBudget();
    }
  }

  Future<void> refreshBuildDetails(Project p) async {
    for (final run in states[p.id]!.runs) {
      if (github.rateLimited) break;
      await loadBuildDetails(p, run, force: true);
    }
  }

  Future<void> refreshProject(
    Project p, {
    bool automatic = false,
    bool force = false,
    bool prepareUpdates = true,
    bool releasesOnly = false,
  }) async {
    final s = states[p.id]!;
    if (s.loading || _needsWindowsAccess(p)) return;
    final source = releaseSource(p);
    if (source.rateLimited) {
      s.releaseError = source.rateLimitMessage;
      if (!releasesOnly) s.buildError = source.rateLimitMessage;
      changed();
      return;
    }
    try {
      if (source == github) await ensureAuth();
    } catch (e) {
      s.releaseError = _message(e);
      if (!releasesOnly) s.buildError = _message(e);
      changed();
      return;
    }
    // Opening Updates must never postpone fetching build history in Library.
    final attemptKey = releasesOnly
        ? 'refresh.releases.v1.${p.id}'
        : 'refresh.attempt.v1.${p.id}';
    final previous = preferences.getInt(attemptKey);
    final interval = automatic
        ? const Duration(minutes: 30)
        : const Duration(minutes: 2);
    if (!force &&
        previous != null &&
        DateTime.now().difference(
              DateTime.fromMillisecondsSinceEpoch(previous),
            ) <
            interval) {
      if (prepareUpdates && !releasesOnly) await _prepareUpdates(p);
      return;
    }
    await preferences.setInt(attemptKey, DateTime.now().millisecondsSinceEpoch);
    s.loading = true;
    changed();
    final oldStable = s.latest(false)?.tag, oldDev = s.latest(true)?.tag;
    final oldRuns = {for (final r in s.runs) r.id: r.status};
    final hadBaseline = s.checked != null;
    try {
      final releases = await source.releases(p, revalidate: force);
      // The development tab may still be closed when an automatic refresh
      // replaces its rolling release. Check the outgoing asset while we can.
      final previous = s.latest(true);
      final identity = installIdentity(p, true);
      if (identity != null &&
          previous?.tag == 'dev' &&
          previous!.apks.any((a) => a['digest'] != null)) {
        unawaited(verifySource(p, true, identity));
      }
      s.releases = _deviceReleases(p, releases);
      s.cachedReleases = false;
      s.releaseError = null;
    } catch (e) {
      s.releaseError = _message(e);
    }
    if (!releasesOnly) {
      if (source.rateLimited) {
        s.buildError = source.rateLimitMessage;
      } else {
        try {
          s.recentRuns = await source.runs(p, revalidate: force);
          s.cachedRuns = false;
          s.buildError = null;
        } catch (e) {
          s.buildError = _message(e);
        }
      }
    }
    if (github.rateLimitedUntil case final until?) {
      await preferences.setInt(
        'github.rateLimitUntil',
        until.millisecondsSinceEpoch,
      );
    }
    if (!releasesOnly && s.releaseError == null && s.buildError == null) {
      s.checked = DateTime.now();
    }
    try {
      await preferences.setString(
        'cache.v1.${p.id}',
        jsonEncode({
          'releases': s.releases.map((r) => r.json).toList(),
          'runs': s.recentRuns.map((r) => r.toCache()).toList(),
          'checked': s.checked?.toIso8601String(),
        }),
      );
      if (hadBaseline) {
        if (s.releaseError == null) {
          if (enabled(p, 'stable') &&
              s.latest(false)?.tag != oldStable &&
              s.latest(false) != null) {
            await device.notify(
              p.id,
              '${p.name} updated',
              s.latest(false)!.tag,
            );
          }
          if (enabled(p, 'dev') &&
              s.latest(true)?.tag != oldDev &&
              s.latest(true) != null) {
            await device.notify(
              p.id,
              '${p.name} development release',
              s.latest(true)!.tag,
            );
          }
        }
        if (!releasesOnly && s.buildError == null) {
          for (final run in s.runs) {
            if (oldRuns[run.id] == run.status) continue;
            if ((run.status == BuildStatus.failure && enabled(p, 'failed')) ||
                (run.status == BuildStatus.success && enabled(p, 'finished'))) {
              await device.notify(
                '${p.id}.${run.id}',
                '${p.name}: ${run.label}',
                run.title,
              );
            }
          }
        }
      }
    } catch (_) {
      /* A notification or cache failure must not hide live data. */
    }
    s.loading = false;
    await _saveBudget();
    changed();
    if (s.releaseError == null &&
        device.android &&
        autoForeground &&
        prepareUpdates) {
      _lastCheck[p.id] = DateTime.now();
    }
    if (prepareUpdates && s.releaseError == null) {
      await _prepareUpdates(p);
    }
  }

  String updateKey(Project p, bool dev) => '${p.id}.${dev ? 'dev' : 'stable'}';

  // Keep Android's release labels, notifications and commit history on the
  // verified APK even when a newer desktop-only prerelease is published.
  List<Release> _deviceReleases(Project p, List<Release> releases) =>
      device.android && p.gameDelivery?['androidPreview'] != null
      ? releases.where((r) => _approvedApk(p, r)).toList()
      : releases;

  bool _approvedApk(Project? project, Release release) {
    if (project == null || project.gameDelivery?['androidPreview'] == null) {
      return true;
    }
    // Never treat a different APK, a second APK or an older test signature
    // as the verified native preview. Use the normal Core downloader.
    return device.android &&
        release.apks.length == 1 &&
        GameDelivery.resolve(
              project,
              [release],
              TargetPlatform.android,
              release.dev,
            ) !=
            null;
  }

  List<Map<String, dynamic>> downloadApks(Release release, {Project? project}) {
    if (!device.android ||
        !_approvedApk(project, release) ||
        !supportsAndroidVersion(project)) {
      return const [];
    }
    return release.matchingApks(
      _supportedAbis,
      allowUnknown: project?.gameDelivery?['androidPreview'] == null,
      singleApkAbis: project?.apkAbisFor(release) ?? const [],
    );
  }

  bool supportsAndroidVersion(Project? project) {
    final minimum = project?.gameDelivery?['androidPreview']?['minSdk'];
    return minimum == null || (minimum is int && (_androidApi ?? 0) >= minimum);
  }

  Iterable<Release> compatibleReleases(Project p, bool dev) =>
      states[p.id]!.releases.where(
        (r) =>
            device.android &&
            r.dev == dev &&
            supportsAndroidVersion(p) &&
            _approvedApk(p, r) &&
            r
                .matchingApks(_supportedAbis, singleApkAbis: p.apkAbisFor(r))
                .isNotEmpty,
      );

  String? versionSummary(Project p, bool dev, {TargetPlatform? platform}) {
    final packageId = dev ? p.devPackageId ?? p.packageId : p.packageId;
    final state = states[p.id]!;
    final target = device.host;
    if (device.windowsX64 && dev) {
      final app = windowsCatalog?.current.builds
          .where((b) => b.release.policy.project == p.id)
          .lastOrNull;
      if (app != null) return 'Latest ${app.release.version}';
      final live = gameFeedFor(
        p.id,
      )?.current.windows.where((w) => w.game == p.id).lastOrNull;
      if (live != null) return 'Latest ${live.version}';
    }
    if (target == TargetPlatform.windows &&
        (!device.windowsX64 || p.gameDelivery?['windowsX64'] == null)) {
      return null;
    }
    if (!device.android && p.packageId != null && p.gameDelivery == null) {
      return null;
    }
    Iterable<Release>? history;
    if (device.android && p.packageId != null) {
      history = compatibleReleases(p, dev);
    } else if (p.gameDelivery != null &&
        (target == TargetPlatform.windows || target == TargetPlatform.macOS)) {
      history = state.releases.where(
        (r) => GameDelivery.resolve(p, [r], target, dev) != null,
      );
    }
    final version = installed[packageId];
    final latest = history == null ? state.latest(dev) : history.firstOrNull;
    if (version == null && latest == null) return null;
    return state.versionSummary(version, dev, history: history);
  }

  bool androidChannel(Project p) {
    final saved = preferences.get('release.development.${p.id}');
    if (saved is bool) return saved;
    final stable = installed[p.packageId];
    if (p.devPackageId != null && p.devPackageId != p.packageId) {
      return stable == null && installed[p.devPackageId] != null;
    }
    return prefersDevelopment(p) ||
        p.distributionDev ||
        (stable?.split('+').first.contains('-') ?? false);
  }

  (Release, Map<String, dynamic>)? androidOffer(
    Project p,
    bool dev,
    String? installed,
  ) {
    Release? best;
    for (final r in compatibleReleases(p, dev)) {
      final version = r.version;
      if (r.json['draft'] == true ||
          !p.includesRelease(r) ||
          version == null ||
          (best != null || installed != null) &&
              (compareAvailableVersion(best?.version ?? installed!, version) ??
                      0) <=
                  0) {
        continue;
      }
      best = r;
    }
    if (best == null) return null;
    final asset = downloadApks(best, project: p).singleOrNull;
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
    return (best, asset);
  }

  bool prefersDevelopment(Project p) {
    final saved = preferences.get('release.development.${p.id}');
    if (saved is bool) return saved;
    // These desktop games have only a Development build. A saved choice
    // always wins, including a deliberately selected empty Stable channel.
    return (device.linux &&
            gramGames != null &&
            p.id == 'gram' &&
            p.repository == 'khonager/gram') ||
        p.developmentFeed ||
        (device.windowsX64 &&
            (switch (p.repository) {
              'khonager/core' => const {
                'shadow-strike-arena',
                'pocket-parade',
                'glowferry',
              }.contains(p.id),
              'khonager/gram' => p.id == 'gram',
              'khonager/Riverfold' => p.id == 'riverfold-currents',
              _ => false,
            }));
  }

  Future<bool> rememberChannel(Project p, bool dev) =>
      preferences.setBool('release.development.${p.id}', dev);

  String? lastSelectedReleaseTag(Project p, bool dev) =>
      preferences.getString('release.selected.${updateKey(p, dev)}');

  Future<bool> rememberRelease(Project p, Release release) => preferences
      .setString('release.selected.${updateKey(p, release.dev)}', release.tag);

  bool autoUpdateEnabled(Project p, bool dev) =>
      p.gameDelivery?['androidPreview'] == null &&
      (preferences.getBool('autoUpdate.${updateKey(p, dev)}') ?? false);

  Future<void> _clearIntent(String key) async {
    await preferences.remove('autoUpdate.pending.$key');
    await preferences.remove('autoUpdate.job.$key');
  }

  Future<void> setAutoUpdate(Project p, bool dev, bool enabled) async {
    if (enabled && (p.devPackageId == null || p.devPackageId == p.packageId)) {
      final other = updateKey(p, !dev);
      await preferences.setBool('autoUpdate.$other', false);
      await _clearIntent(other);
    }
    await preferences.setBool('autoUpdate.${updateKey(p, dev)}', enabled);
    if (!enabled) {
      await _clearIntent(updateKey(p, dev));
    }
    autoUpdateErrors.remove(updateKey(p, dev));
    _attemptedAsset.remove(updateKey(p, dev));
    changed();
    if (enabled) {
      await refreshProject(p, automatic: true);
    }
  }

  bool autoForeground = true;
  bool _checkingEnabled = false;
  final _lastCheck = <String, DateTime>{};
  final _attemptedAsset = <String, String>{};

  Future<void> checkEnabledUpdates() async {
    if (!device.android ||
        _disposed ||
        !autoForeground ||
        _checkingEnabled ||
        refreshing ||
        updates?.busy == true) {
      return;
    }
    _checkingEnabled = true;
    try {
      for (final p in projects) {
        if (_disposed ||
            !autoForeground ||
            refreshing ||
            updates?.busy == true ||
            github.rateLimited ||
            github.lowBudget) {
          return;
        }
        if (states[p.id]?.loading != false) continue;
        final eligible = [false, true].any((dev) {
          final pkg = dev ? p.devPackageId ?? p.packageId : p.packageId;
          return pkg != null &&
              autoUpdateEnabled(p, dev) &&
              installed[pkg] != null &&
              downloads[updateKey(p, dev)]?['phase'] == 'none';
        });
        if (!eligible) continue;
        final last = _lastCheck[p.id];
        if (last != null &&
            DateTime.now().difference(last) < const Duration(minutes: 15)) {
          continue;
        }
        _lastCheck[p.id] = DateTime.now();
        await refreshProject(
          p,
          automatic: true,
          releasesOnly: true,
          force: true,
        );
      }
    } finally {
      _checkingEnabled = false;
    }
  }

  final _preparing = <String>{};

  Future<void> _prepareUpdates(Project p) async {
    if (!device.android || _disposed || !autoForeground) return;
    for (final dev in [false, true]) {
      if (!autoUpdateEnabled(p, dev) || updates?.operation(p.id) != null) {
        continue;
      }
      final key = updateKey(p, dev);
      final pkg = dev ? p.devPackageId ?? p.packageId : p.packageId;
      final current = pkg == null ? null : installed[pkg];
      final history = compatibleReleases(p, dev).toList();
      final release = history.firstOrNull;
      if (current == null ||
          release?.version == null ||
          current.replaceFirst(RegExp(r'^v'), '') == release!.version ||
          downloads[key]?['phase'] != 'none') {
        continue;
      }
      final behind = states[p.id]!.versionsBehind(
        current,
        dev,
        history: history,
      );
      if (behind != null
          ? behind <= 0
          : (compareAvailableVersion(current, release.version!) ?? 0) <= 0) {
        continue;
      }
      final apks = downloadApks(release, project: p);
      final asset = apks.singleOrNull;
      if (asset == null) {
        autoUpdateErrors[key] = 'Choose an APK manually for this release.';
        changed();
        continue;
      }
      final target = '${asset['id']}:${asset['digest']}';
      if (_attemptedAsset[key] == target || !_preparing.add(key)) continue;
      try {
        final url = await apkDownloadUrl(asset);
        if (_disposed ||
            !autoForeground ||
            installed[pkg] != current ||
            !identical(compatibleReleases(p, dev).firstOrNull, release) ||
            updates?.operation(p.id) != null ||
            !autoUpdateEnabled(p, dev) ||
            downloads[key]?['phase'] != 'none') {
          continue;
        }
        final job = await device.download(
          key,
          asset['name'] as String,
          url,
          pkg,
          asset: asset,
          releaseTag: release.tag,
        );
        if (job != null && job.isNotEmpty) _attemptedAsset[key] = target;
        // An earlier approval must never transfer to a manual download at
        // the same rolling tag. Android binds this UUID to one asset and
        // checks it again immediately before entering PackageInstaller.
        if (job != null &&
            job.isNotEmpty &&
            autoUpdateEnabled(p, dev) &&
            await preferences.setString('autoUpdate.job.$key', job)) {
          await preferences.setBool('autoUpdate.pending.$key', true);
        }
        autoUpdateErrors.remove(key);
        await pollDevice();
      } catch (e) {
        autoUpdateErrors[key] = e is PlatformException
            ? e.message ?? 'Could not download this update.'
            : _message(e);
        changed();
      } finally {
        _preparing.remove(key);
      }
    }
  }

  String _message(Object e) => e is GitHubException
      ? e.message
      : e is GitHubAuthException
      ? e.message
      : 'Could not refresh. Check your connection and retry. Saved information is shown when available.';

  // Device-flow refresh tokens rotate. A second request must wait for
  // the first one to save the new pair instead of reusing the previous token.
  Future<void>? _rotation;
  bool _changingAccount = false;
  Future<void> ensureAuth() async {
    if (_changingAccount) {
      throw const GitHubAuthException('GitHub access is changing.');
    }
    final current = _credentials;
    if (current == null || !current.needsRefresh) return;
    await (_rotation ??= _rotate(current).whenComplete(() => _rotation = null));
  }

  Future<void> _rotate(GitHubCredentials current) async {
    final updated = await auth.refresh(current);
    if (_disposed || !identical(current, _credentials)) {
      return;
    }
    await device.storeGitHubAuth(jsonEncode(updated.toJson()));
    _credentials = updated;
    github.token = updated.token;
  }

  Future<String> apkDownloadUrl(Map<String, dynamic> asset) async {
    if (asset['url'] is String &&
        (asset['url'] as String).startsWith(
          'https://api.github.com/repos/khonager/core/releases/assets/',
        )) {
      return publicGitHub.apkDownloadUrl(asset);
    }
    await ensureAuth();
    return github.apkDownloadUrl(asset);
  }

  bool enabled(Project p, String type) =>
      preferences.getBool('notify.${p.id}.$type') ?? false;
  Future<bool> setNotification(Project p, String type, bool enabled) async {
    if (enabled && !await device.requestNotifications()) return false;
    await preferences.setBool('notify.${p.id}.$type', enabled);
    changed();
    return true;
  }

  Future<void> connect(String? token) => _changeAccount(token, null);

  Future<void> connectCredentials(GitHubCredentials credentials) =>
      _changeAccount(null, credentials);

  Future<void> _changeAccount(
    String? token,
    GitHubCredentials? credentials,
  ) async {
    if (_changingAccount || refreshing || states.values.any((s) => s.loading)) {
      throw StateError(
        'Wait for the current refresh to finish, then try again.',
      );
    }
    _changingAccount = true;
    try {
      try {
        await _rotation;
      } catch (_) {
        // An expired or revoked account must still be removable.
      }
      if (token != null) await github.validateToken(token);
      if (credentials != null && credentials is! GitHubDeviceSession) {
        await github.validateToken(credentials.token);
      }
      if (credentials is GitHubDeviceSession && !device.secureStorage) {
        throw const GitHubAuthException('Secure storage is unavailable.');
      }
      await device.storeGitHubAuth(
        credentials == null ? null : jsonEncode(credentials.toJson()),
      );
      await device.storeToken(token);
      _credentials = credentials;
      github.token = credentials?.token ?? token;
      deviceError = null;
    } finally {
      _changingAccount = false;
    }
    await _clearAccountCache();
  }

  Future<void> _clearAccountCache() async {
    await preferences.remove('github.rateLimitUntil');
    await preferences.remove('github.budgetRemaining');
    await preferences.remove('github.budgetReset');
    await preferences.remove('commits.cache.v1');
    await preferences.remove('commits.cache.v2');
    for (final project in projects) {
      for (final dev in [false, true]) {
        await preferences.remove(
          'commits.refresh.v2.${commitKey(project, dev)}',
        );
      }
    }
    for (final repository in projects.map((p) => p.repository).toSet()) {
      await preferences.remove('commits.refresh.v1.$repository');
    }
    commits = [];
    commitsErrors.clear();
    commitsHasMore.clear();
    _commitPages.clear();
    _historicalJobs.clear();
    _historicalBuilds.clear();
    // Clear account-dependent cached data when changing access.
    for (final project in projects) {
      await preferences.remove('cache.v1.${project.id}');
      await preferences.remove('refresh.attempt.v1.${project.id}');
      states[project.id] = ProjectState();
    }
    changed();
    if (!device.linux) await refresh();
  }

  final _renewAfter = <String, DateTime>{};
  final _renewFailures = <String, int>{};
  final _blockedRenewals = <String>{};
  final _renewing = <String>{};
  final _resuming = <String>{};

  Future<void> resumeDownload(String key) async {
    final row = downloads[key];
    final job = row?['transferId'];
    if (_disposed ||
        row?['phase'] != 'downloading' ||
        job is! String ||
        !_resuming.add(job)) {
      return;
    }
    try {
      if (row?['job'] == job && row?['api'] is String) {
        _renewAfter.remove(job);
        _renewFailures.remove(job);
        _blockedRenewals.remove(job);
        unawaited(_renewDownload(key, job, row!['api'] as String));
      } else {
        await device.resumeDownload(key, job);
      }
      await pollDevice();
    } finally {
      _resuming.remove(job);
    }
  }

  Future<void> cancelDownload(String key) async {
    await _clearIntent(key);
    await device.cancel(key);
    await pollDevice();
  }

  Future<void> _renewDownload(String key, String job, String api) async {
    final now = DateTime.now();
    if (_disposed ||
        _changingAccount ||
        !github.connected ||
        _blockedRenewals.contains(job) ||
        (_renewAfter[job]?.isAfter(now) ?? false) ||
        !_renewing.add(job)) {
      return;
    }
    try {
      await ensureAuth();
      final url = await github.signedApkUrl(api);
      if (_disposed ||
          _changingAccount ||
          !github.connected ||
          downloads[key]?['job'] != job ||
          downloads[key]?['api'] != api) {
        return;
      }
      await device.renewDownload(key, job, url);
      _renewFailures.remove(job);
    } catch (e) {
      if (e is TimeoutException || e is http.ClientException) {
        _renewFailures[job] = ((_renewFailures[job] ?? 0) + 1).clamp(1, 5);
      } else {
        _blockedRenewals.add(job);
      }
    } finally {
      final delay = 15 << (_renewFailures[job] ?? 0);
      _renewAfter[job] = DateTime.now().add(Duration(seconds: delay));
      _renewing.remove(job);
    }
  }

  String? installIdentity(Project p, bool dev) =>
      _identities[dev ? p.devPackageId ?? p.packageId : p.packageId];

  Future<String?> verifySource(Project p, bool dev, String identity) async {
    final pkg = dev ? p.devPackageId ?? p.packageId : p.packageId;
    if (pkg == null || installIdentity(p, dev) != identity) return null;
    final key = 'installed.source.v1.${commitKey(p, dev)}.$pkg';
    final before = states[p.id]!.releases;
    try {
      final digest = await (_digests[identity] ??= device.installedDigest(
        pkg,
        identity,
      ));
      if (digest == null) _digests.remove(identity);
      if (digest == null || installIdentity(p, dev) != identity) return null;
      final current = states[p.id]!.releases;
      final sha = installedSource(
        identical(before, current) ? current : [...before, ...current],
        dev,
        digest,
        preferences.getString(key),
        repository: p.repository,
        installedVersion: installed[pkg],
      );
      if (sha != null && preferences.getString(key) != '$digest:$sha') {
        await preferences.setString(key, '$digest:$sha');
      }
      return sha;
    } catch (_) {
      _digests.remove(identity);
      // Unreadable APKs and unavailable metadata have no reliable boundary.
      return null;
    }
  }

  // The base APK digest binds package, version code, signing block and bytes.
  // Neither a rolling tag nor a versionName alone identifies an installed APK.
  Future<Map<String, dynamic>> _transferStatus(
    String key,
    String? pkg, {
    required bool statusOnly,
  }) async {
    final data = await device.status(key, pkg);
    final job = data['transferId'],
        identity = data['identity'],
        target = data['targetDigest'];
    if (pkg == null ||
        job is! String ||
        identity is! String ||
        target is! String ||
        !RegExp(r'^sha256:[0-9a-fA-F]{64}$').hasMatch(target)) {
      return data;
    }
    String? actual;
    try {
      actual = await (_digests[identity] ??= device.installedDigest(
        pkg,
        identity,
      ));
    } catch (_) {
      // Keep the original transfer available when Android cannot read base.apk.
    }
    if (actual == null) _digests.remove(identity);
    if (_disposed || actual != target.toLowerCase()) return data;
    if (!await device.retireInstalled(key, pkg, job, identity, target)) {
      // A replacement or a newer job won the race. Never install a stale result.
      final latest = await device.status(key, pkg);
      if (!statusOnly &&
          (latest['transferId'] != job || latest['identity'] != identity)) {
        _pollAgain = true;
      }
      return latest;
    }
    autoUpdateErrors.remove(key);
    await _clearIntent(key);
    return {'phase': 'none', 'identity': identity, 'version': data['version']};
  }

  final _unread = <String>{};
  bool _pollAgain = false;
  Future<void> pollDevice({
    bool activeOnly = false,
    bool statusOnly = false,
  }) async {
    if (!device.android || _disposed) return;
    // A package can change while Library and Updates both resume. The
    // foreground list needs a complete snapshot, even after a partial poll.
    if (statusOnly) {
      while (_polling != null) {
        await _polling!.future;
        if (_disposed) return;
      }
    } else if (_polling != null) {
      if (!activeOnly) _pollAgain = true;
      return;
    }
    _polling = Completer<void>();
    var incomplete = false;
    try {
      for (final p in projects) {
        for (final dev in [false, true]) {
          final key = '${p.id}.${dev ? 'dev' : 'stable'}';
          final pkg = dev ? p.devPackageId ?? p.packageId : p.packageId;
          if (activeOnly &&
              !const {
                'installing',
                'downloading',
                'ready',
              }.contains(downloads[key]?['phase']) &&
              !_settling.containsKey(key) &&
              !_unread.contains(key)) {
            continue;
          }
          final Map<String, dynamic> data;
          try {
            data = await _transferStatus(key, pkg, statusOnly: statusOnly);
            _unread.remove(key);
          } catch (_) {
            incomplete = true;
            if (pkg != null) _identities.remove(pkg);
            _unread.add(key);
            continue;
          }
          final job = data['transferId'];
          if (job is String && data['installError'] != null) {
            if (_settling[key]?.$1 != job) {
              _settling[key] = (job, 15);
            }
          } else {
            _settling.remove(key);
          }
          final last = downloads[key];
          if (job is String &&
              last?['transferId'] == job &&
              last?['offline'] == true &&
              data['offline'] == false &&
              _renewFailures.containsKey(job)) {
            _renewAfter.remove(job);
          }
          downloads[key] = data;
          if (data['job'] case final String job) {
            final api = data['api'];
            if (!github.connected ||
                api is! String ||
                _blockedRenewals.contains(job)) {
              data['recovery'] = 'paused';
              data['needsAccess'] = !github.connected;
            } else {
              unawaited(_renewDownload(key, job, api));
            }
          }
          if (preferences.getBool('autoUpdate.pending.$key') == true &&
              !_preparing.contains(key) &&
              (job == null ||
                  preferences.getString('autoUpdate.job.$key') != job ||
                  data['phase'] == 'failed' ||
                  data['phase'] == 'none')) {
            await _clearIntent(key);
          }
          if (pkg != null) {
            _identities.remove(pkg);
            if (data['identity'] case final String identity) {
              _identities[pkg] = identity;
            }
            if (data['version'] != null) {
              installed[pkg] = data['version'] as String;
            } else {
              installed.remove(pkg);
            }
          }
        }
      }
      // Opening Updates can inspect an existing job without dispatching it.
      if (statusOnly ||
          incomplete ||
          downloads.values.any((d) => d['phase'] == 'installing')) {
        changed();
        return;
      }
      for (final p in projects) {
        for (final dev in [false, true]) {
          final key = updateKey(p, dev);
          if (!autoUpdateEnabled(p, dev) ||
              downloads[key]?['phase'] != 'ready' ||
              preferences.getBool('autoUpdate.pending.$key') != true) {
            continue;
          }
          final job = downloads[key]?['transferId'];
          if (job is! String ||
              preferences.getString('autoUpdate.job.$key') != job) {
            continue;
          }
          if (!await preferences.setBool('autoUpdate.pending.$key', false)) {
            continue;
          }
          await preferences.remove('autoUpdate.job.$key');
          if (_disposed || !autoUpdateEnabled(p, dev)) continue;
          try {
            await device.installAutomatic(key, job);
            downloads[key] = {...?downloads[key], 'phase': 'installing'};
            changed();
            return;
          } catch (e) {
            autoUpdateErrors[key] = e is PlatformException
                ? e.message ?? 'Could not start the Android installer.'
                : 'Could not start the Android installer.';
          }
        }
      }
      changed();
    } catch (_) {
      _identities.clear();
      deviceError =
          'Android app status could not be read. Restart Core to retry.';
      changed();
    } finally {
      _digests.removeWhere(
        (identity, _) => !_identities.containsValue(identity),
      );
      _polling!.complete();
      _polling = null;
      if (_pollAgain) {
        _pollAgain = false;
        unawaited(pollDevice());
      }
    }
  }

  Map<String, dynamic>? transfer(Project p) {
    for (final phase in ['installing', 'downloading', 'ready', 'failed']) {
      for (final channel in ['stable', 'dev']) {
        final d = downloads['${p.id}.$channel'];
        if (d?['phase'] == phase) return d;
      }
    }
    return null;
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    updates?.dispose();
    gameCatalog?.dispose();
    extraGames?.dispose();
    gramGames?.dispose();
    shadowGames?.dispose();
    windowsCatalog?.dispose();
    github.dispose();
    super.dispose();
  }
}
