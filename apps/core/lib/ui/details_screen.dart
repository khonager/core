import '../data/windows_snapshot.dart';
import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'paired_actions.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';

import '../data/library.dart';
import '../data/android_updates.dart';
import 'updates_screen.dart';
import '../data/github.dart';
import '../data/github_device_flow.dart';
import 'github_device_dialog.dart';
import '../domain/project.dart';
import '../domain/game_delivery.dart';
import 'android_transfer.dart';
import 'build_activity.dart';
import 'github_sign_in_dialog.dart';
import 'linux_install.dart';
import 'windows_install_stub.dart' if (dart.library.io) 'windows_install.dart';
import 'open_app.dart';
import 'theme.dart';

class DetailsScreen extends StatefulWidget {
  const DetailsScreen({
    super.key,
    required this.project,
    required this.library,
    this.embedded = false,
  });
  final Project project;
  final Library library;
  final bool embedded;
  @override
  State<DetailsScreen> createState() => _DetailsScreenState();
}

class _DetailsScreenState extends State<DetailsScreen> {
  late bool dev;
  bool busy = false, copying = false;
  bool initialMetadataReady = false;
  bool refreshingDetails = false;
  bool historyRequested = false;
  bool get catalogOnly => !historyRequested && lib.windowsAppFeed(p);
  Future<void>? initialRefresh;
  final selectedReleaseTags = <bool, String>{};
  (bool, String?, List<Release>)? verification;
  String? installedSha;

  void checkInstallation() async {
    final identity = lib.installIdentity(p, dev);
    final request = (dev, identity, lib.states[p.id]!.releases);
    if (verification == request) return;
    verification = request;
    installedSha = null;
    if (identity == null) return;
    final sha = await lib.verifySource(p, dev, identity);
    if (mounted && verification == request) {
      setState(() => installedSha = sha);
    }
  }

  int pollTicks = 0;
  Timer? buildPoll;
  Project get p => widget.project;
  Library get lib => widget.library;

  @override
  void initState() {
    super.initState();
    dev =
        lib.updates?.operation(p.id)?.item.development ??
        lib.prefersDevelopment(p);
    lib.addListener(loadVisibleBuilds);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) initialRefresh = loadProject();
    });
    buildPoll = Timer.periodic(const Duration(minutes: 2), (_) {
      if (mounted &&
          !catalogOnly &&
          lib.states[p.id]?.recentRuns.any(
                (run) => run.status == BuildStatus.running,
              ) ==
              true &&
          !lib.github.lowBudget &&
          (lib.github.connected || ++pollTicks % 5 == 0)) {
        lib.refreshBuilds(p, automatic: true);
      }
    });
  }

  Future<void> loadProject() async {
    if (catalogOnly) {
      await lib.windowsCatalog!.refreshQuietly();
      return;
    }
    checkInstallation();
    if (lib.updates?.operation(p.id) == null) {
      await lib.refreshProject(p, automatic: true);
    }
    if (!mounted) return;
    initialMetadataReady = true;
    loadVisibleBuilds();
    await lib.refreshCommits(p, dev: dev);
  }

  void loadVisibleBuilds() {
    checkInstallation();
    if (!initialMetadataReady) return;
    final state = lib.states[p.id];
    if (state == null) return;
    for (final run in state.runs) {
      if (!state.buildDetails.containsKey(run.id) &&
          !state.buildDetailsLoading.contains(run.id) &&
          !state.buildDetailsErrors.containsKey(run.id)) {
        lib.loadBuildDetails(p, run);
      }
    }
  }

  @override
  void dispose() {
    buildPoll?.cancel();
    lib.removeListener(loadVisibleBuilds);
    super.dispose();
  }

  Future<void> refreshDetails() async {
    if (refreshingDetails) return;
    WindowsSnapshot.invalidate(lib, p.id);
    if (catalogOnly) {
      setState(() => refreshingDetails = true);
      try {
        await lib.windowsCatalog!.refresh(force: true);
      } finally {
        if (mounted) setState(() => refreshingDetails = false);
      }
      return;
    }
    if (lib.device.windowsX64) {
      unawaited(lib.gameFeedFor(p.id)?.refresh(force: true));
      unawaited(lib.windowsCatalog?.refresh(force: true));
    }
    setState(() => refreshingDetails = true);
    try {
      await initialRefresh;
      if (!mounted) return;
      await lib.pollDevice();
      if (!mounted) return;
      await lib.refreshProject(p, force: true);
      if (!mounted) return;
      await lib.refreshCommits(p, dev: dev, automatic: false);
      await lib.refreshBuildDetails(p);
    } finally {
      if (mounted) setState(() => refreshingDetails = false);
    }
  }

  String estimate(Duration duration) {
    final minutes = (duration.inSeconds / 60).ceil();
    if (minutes <= 0) return 'under 1 min';
    if (minutes < 60) return '$minutes min';
    final hours = minutes ~/ 60;
    final rest = minutes % 60;
    return rest == 0 ? '$hours h' : '$hours h $rest min';
  }

  Duration remaining(Duration expected, Duration elapsed) {
    if (elapsed.isNegative) return expected;
    final left = expected - elapsed;
    return left.isNegative ? Duration.zero : left;
  }

  BuildTarget get target => lib.device.android
      ? BuildTarget.android
      : lib.device.windows
      ? BuildTarget.windows
      : lib.device.linux
      ? BuildTarget.linux
      : BuildTarget.web;

  Iterable<Widget> buildActivity(ProjectState state) sync* {
    final runs = state.runs;
    final primary = primaryBuild(runs, target, dev: dev);
    if (primary == null) return;
    yield buildCard(primary, state);
    if (runs.length > 1) {
      yield ExpansionTile(
        key: PageStorageKey('workflows-${p.id}-$dev'),
        tilePadding: EdgeInsets.zero,
        title: Text('Other workflows (${runs.length - 1})'),
        children: [
          for (final run in runs)
            if (run != primary) buildCard(run, state),
        ],
      );
    }
  }

  Widget buildCard(BuildRun run, ProjectState s) => Padding(
    key: ValueKey(run.id),
    padding: const EdgeInsets.only(top: 12),
    child: Material(
      color: CoreColors.surface,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: () => open(run.url),
        onLongPress: () => logs(run),
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    switch (run.status) {
                      BuildStatus.success => Icons.check_circle_outline,
                      BuildStatus.failure => Icons.error_outline,
                      BuildStatus.running => Icons.schedule,
                      _ => Icons.remove_circle_outline,
                    },
                    color: CoreColors.status(run.status),
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      run.label,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                  const Icon(Icons.open_in_new_rounded, size: 18),
                ],
              ),
              const SizedBox(height: 8),
              Text(run.title, style: Theme.of(context).textTheme.titleMedium),
              Text('${run.branch} · ${run.sha}'),
              if (run.status == BuildStatus.running)
                StreamBuilder<int>(
                  stream: Stream.periodic(const Duration(seconds: 5), (i) => i),
                  builder: (_, _) => buildProgress(run, s),
                )
              else
                buildProgress(run, s),
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed: copying ? null : () => logs(run),
                icon: const Icon(Icons.copy_rounded, size: 18),
                label: Text(copying ? 'Getting logs…' : 'Copy full log'),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget buildProgress(BuildRun run, ProjectState state) {
    final details = state.buildDetails[run.id];
    final failed = details?.failedStep;
    final failedJob = details?.failedJob;
    final active = details?.activeStep;
    final steps = details?.steps ?? [];
    final done = steps.where((pair) => pair.$2.done).length;
    final now = DateTime.now();
    final priorTotal = details?.previousTotalDuration;
    final elapsed = run.elapsedAt(now);
    final progress = run.estimatedProgress(now, priorTotal);
    final priorStep = active == null
        ? null
        : details?.previousStepDuration(active.$1, active.$2);
    final stepStarted = active?.$2.startedAt;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 10),
        if (run.status == BuildStatus.running ||
            run.status == BuildStatus.success) ...[
          LinearProgressIndicator(
            minHeight: 6,
            borderRadius: BorderRadius.circular(4),
            color: CoreColors.status(run.status),
            backgroundColor: CoreColors.background,
            value: progress,
          ),
          const SizedBox(height: 8),
        ],
        if (failed != null)
          Text(
            'Failed at ${failed.$1.name} · ${failed.$2.name}',
            style: TextStyle(color: CoreColors.red),
          )
        else if (failedJob != null)
          Text(
            'Failed in ${failedJob.name}',
            style: TextStyle(color: CoreColors.red),
          )
        else if (active != null)
          Text('Now: ${active.$1.name} · ${active.$2.name}')
        else if (run.status == BuildStatus.running)
          const Text('Waiting for the next GitHub Actions step')
        else if (run.status == BuildStatus.success)
          const Text('All steps completed'),
        if (elapsed != null && progress != null)
          Text('Estimated progress · ${(progress * 100).floor()}%'),
        if (steps.isNotEmpty) Text('$done of ${steps.length} steps completed'),
        if (active != null && priorStep != null && stepStarted != null)
          Text(
            now.difference(stepStarted) > priorStep
                ? 'Current step: running longer than the previous ~${estimate(priorStep)}'
                : 'Current step: ~${estimate(priorStep)} total · ~${estimate(remaining(priorStep, now.difference(stepStarted)))} left',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        if (priorTotal != null)
          Text(
            run.status == BuildStatus.running && elapsed != null
                ? elapsed >= priorTotal
                      ? 'Build: running longer than the previous ~${estimate(priorTotal)}'
                      : 'Build: ~${estimate(priorTotal)} total · ~${estimate(remaining(priorTotal, elapsed))} left'
                : 'Previous successful build: ${estimate(priorTotal)}',
            style: Theme.of(context).textTheme.bodySmall,
          )
        else if (details != null)
          Text(
            'Time estimates appear after a successful build.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        if (state.buildDetailsErrors[run.id] case final error?)
          Text(error, style: Theme.of(context).textTheme.bodySmall),
        if (state.buildDetailsLoading.contains(run.id))
          Text(
            'Loading build steps…',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        if (steps.isNotEmpty)
          ExpansionTile(
            key: PageStorageKey('steps-${p.id}-$dev-${run.id}'),
            tilePadding: EdgeInsets.zero,
            title: const Text('View build steps'),
            children: [
              for (final (job, step) in steps)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    step.failed
                        ? Icons.error_outline
                        : step.done
                        ? Icons.check_circle_outline
                        : step.status == 'in_progress'
                        ? Icons.sync_rounded
                        : Icons.schedule,
                    size: 18,
                    color: step.failed ? CoreColors.red : CoreColors.muted,
                  ),
                  title: Text(step.name),
                  subtitle: Text(job.name),
                  trailing: step.duration == null
                      ? null
                      : Text(estimate(step.duration!)),
                ),
            ],
          ),
      ],
    );
  }

  void message(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<void> action(
    Future<void> Function() work, {
    String? releaseUrl,
    String? packageId,
  }) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await work();
    } catch (e) {
      if (e is PlatformException &&
          (e.code == 'signing' || e.code == 'downgrade') &&
          mounted) {
        if (p.gameDelivery?['androidPreview'] != null) {
          await showDialog<void>(
            context: context,
            builder: (context) => AlertDialog(
              title: const Text('Keep your installed game'),
              content: const Text(
                'Android cannot replace this preview. Uninstalling could erase your progress. Keep your current copy until a compatible update is available.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Close'),
                ),
              ],
            ),
          );
          return;
        }
        final downgrade = e.code == 'downgrade';
        final canUninstall =
            downgrade && e.details != true && packageId != null;
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => CoreActionDialog(
            title: Text(
              downgrade ? 'Install an older version' : 'Cannot update this app',
            ),
            content: Text(
              canUninstall
                  ? '${e.message} Uninstalling clears the app’s saved data. Then return here and tap Install downloaded APK.'
                  : '${e.message}\n\nDownload the release APK in your browser before uninstalling the existing app. Then install the downloaded APK from your browser or Files. Uninstalling clears the app’s saved data.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Close'),
              ),
              if (canUninstall || releaseUrl != null)
                FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: Text(canUninstall ? 'Uninstall' : 'Open release'),
                ),
            ],
          ),
        );
        if (confirmed == true && mounted) {
          try {
            if (canUninstall) {
              await lib.device.uninstall(packageId);
            } else {
              await lib.device.open(releaseUrl!);
            }
          } catch (_) {
            message(
              canUninstall
                  ? 'Could not open the Android uninstaller.'
                  : 'Could not open this release in your browser.',
            );
          }
        }
      } else {
        message(
          e is PlatformException
              ? e.message ?? 'This device could not complete the action.'
              : e.toString(),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> open(String url) => action(() => lib.device.open(url));
  Future<void> signIn() async {
    final auth = lib.auth;
    final credentials = auth is GitHubDeviceFlow
        ? await showGitHubDeviceDialog(context, auth)
        : await showDialog<GitHubCredentials>(
            context: context,
            builder: (context) =>
                GitHubSignInDialog(auth: lib.auth, device: lib.device),
          );
    if (credentials == null || !mounted) return;
    await action(() async {
      await lib.connectCredentials(credentials);
      message('GitHub connected.');
    });
  }

  Future<void> logs(BuildRun run) async {
    if (copying) return;
    setState(() => copying = true);
    try {
      final text = await lib.github.logs(p, run);
      await Clipboard.setData(ClipboardData(text: text));
      message('Full build log copied.');
    } catch (e) {
      if (e is GitHubException && e.needsAccess && mounted) {
        await access();
        message('If connected, tap Copy full log again.');
      } else {
        message(e.toString());
      }
    } finally {
      if (mounted) setState(() => copying = false);
    }
  }

  Future<void> access() async {
    final token = await askForGitHubToken(context, lib, message);
    if (token == null || !mounted) return;
    await action(() async {
      await lib.connect(token.isEmpty ? null : token);
      message(token.isEmpty ? 'GitHub disconnected.' : 'GitHub connected.');
    });
  }

  Future<void> notifications() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
            child: StatefulBuilder(
              builder: (context, update) => Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Notifications',
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    lib.device.android
                        ? 'Core checks for changes when you open or refresh the app. Background alerts are not available in this version.'
                        : 'Notifications are available in the Android app.',
                  ),
                  const SizedBox(height: 16),
                  for (final option in {
                    'stable': 'Stable releases',
                    'dev': 'Development releases',
                    'failed': 'Failed builds',
                    'finished': 'Successful builds',
                  }.entries)
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(option.value),
                      value: lib.enabled(p, option.key),
                      onChanged: !lib.device.android
                          ? null
                          : (value) async {
                              try {
                                final saved = await lib.setNotification(
                                  p,
                                  option.key,
                                  value,
                                );
                                if (!saved) {
                                  message(
                                    'Allow notifications for Core in Android app settings.',
                                  );
                                }
                                if (context.mounted) update(() {});
                              } catch (_) {
                                message(
                                  'Could not save notification preference.',
                                );
                              }
                            },
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  ({
    List<Release> releases,
    Map<Release, List<Map<String, dynamic>>> downloads,
    Iterable<Release> compatible,
    Release? defaultRelease,
    Release? selectedRelease,
  })
  releaseChoices(bool development) {
    final releases = lib.states[p.id]!.releases
        .where((release) => release.dev == development)
        .toList();
    final downloads = <Release, List<Map<String, dynamic>>>{};
    for (final release in releases) {
      final assets = lib.downloadApks(release, project: p);
      if (assets.isNotEmpty) downloads[release] = assets;
    }
    final compatible = lib.device.android && p.packageId != null
        ? lib.compatibleReleases(p, development).toSet()
        : downloads.keys;
    final rememberedTag = lib.lastSelectedReleaseTag(p, development);
    final defaultRelease =
        compatible.firstOrNull ??
        downloads.keys
            .where((release) => release.tag == rememberedTag)
            .firstOrNull ??
        downloads.keys.firstOrNull ??
        releases.firstOrNull;
    final selectedTag = selectedReleaseTags[development];
    final selectedRelease =
        downloads.keys
            .where((release) => release.tag == selectedTag)
            .firstOrNull ??
        defaultRelease;
    return (
      releases: releases,
      downloads: downloads,
      compatible: compatible,
      defaultRelease: defaultRelease,
      selectedRelease: selectedRelease,
    );
  }

  Future<void> chooseVersion() async {
    final development = dev;
    final choice = await showModalBottomSheet<Release>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * .6,
          child: Column(
            children: [
              Text(
                'App versions',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              Expanded(
                child: ListenableBuilder(
                  listenable: lib,
                  builder: (context, _) {
                    final choices = releaseChoices(development);
                    final releases = choices.downloads.keys.toList();
                    if (releases.isEmpty) {
                      return const Center(
                        child: Text('No downloadable versions available.'),
                      );
                    }
                    return ListView.builder(
                      itemCount: releases.length,
                      itemBuilder: (context, index) {
                        final release = releases[index];
                        final selected =
                            release.tag == choices.selectedRelease?.tag;
                        return ListTile(
                          title: Text(release.versionLabel),
                          subtitle: Text(
                            MaterialLocalizations.of(
                              context,
                            ).formatMediumDate(release.date.toLocal()),
                          ),
                          selected: selected,
                          trailing: selected
                              ? const Icon(Icons.check_rounded)
                              : null,
                          onTap: () => Navigator.pop(context, release),
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (choice == null || !mounted) return;
    setState(() => selectedReleaseTags[choice.dev] = choice.tag);
    await rememberRelease(choice);
  }

  Future<void> selectChannel(bool development) async {
    setState(() => dev = development);
    checkInstallation();
    if (!catalogOnly) lib.refreshCommits(p, dev: dev);
    try {
      if (await lib.rememberChannel(p, development)) return;
    } catch (_) {
      // Keep the selected tab usable even when storage is unavailable.
    }
    message('Could not save your release channel.');
  }

  Future<void> rememberRelease(Release release) async {
    if (!lib.device.android) return;
    try {
      if (await lib.rememberRelease(p, release)) return;
    } catch (_) {
      // Keep the current selection if preferences are unavailable.
    }
    message('Could not save your version selection.');
  }

  Future<void> download(
    Release release,
    List<Map<String, dynamic>> assets,
    String? packageId,
    String key,
  ) async {
    final asset =
        assets.singleOrNull ??
        await showModalBottomSheet<Map<String, dynamic>>(
          context: context,
          isScrollControlled: true,
          builder: (context) => SafeArea(
            child: SingleChildScrollView(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Choose an APK',
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                    const SizedBox(height: 12),
                    for (final a in assets)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.android_rounded),
                        title: Text(a['name'] as String),
                        subtitle: Text(
                          '${((a['size'] as num) / 1048576).toStringAsFixed(1)} MB',
                        ),
                        trailing: const Icon(Icons.download_rounded),
                        onTap: () => Navigator.pop(context, a),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
    if (asset == null || !mounted) return;
    final queue = lib.updates;
    if (queue?.operation(p.id) != null) return;
    if (queue?.source case final AndroidUpdates source) {
      final item = source.forDetails(p, dev, release, asset);
      if (item != null) {
        if (item.disabledReason != null || queue!.busy) {
          message(item.disabledReason ?? 'Finish the current updates first.');
          return;
        }
        final task = queue.submit(item);
        await rememberRelease(release);
        await task;
        return;
      }
    }
    await action(() async {
      final url = await lib.apkDownloadUrl(asset);
      await lib.device.download(
        key,
        asset['name'] as String,
        url,
        packageId,
        asset: asset,
        releaseTag: release.tag,
      );
      await rememberRelease(release);
      await lib.pollDevice();
    });
  }

  Widget commitIndicator(BuildStatus status) {
    final (icon, label) = switch (status) {
      BuildStatus.success => (Icons.check_circle_outline, 'Build passed'),
      BuildStatus.running => (Icons.schedule, 'Build queued or running'),
      BuildStatus.failure => (Icons.error_outline, 'Build failed'),
      BuildStatus.cancelled => (
        Icons.remove_circle_outline,
        'Build cancelled or skipped',
      ),
      BuildStatus.unknown => (Icons.help_outline, 'No build information'),
    };
    return Tooltip(
      message: label,
      child: Icon(icon, size: 20, color: CoreColors.status(status)),
    );
  }

  String commitSubtitle(
    BuildContext context,
    ProjectCommit commit,
    DateTime now,
  ) {
    final date = commit.date.toLocal();
    final age = now.difference(date);
    final localizations = MaterialLocalizations.of(context);
    final dateLabel = localizations.formatMediumDate(date);
    if (age.isNegative || age >= const Duration(hours: 24)) {
      return '$dateLabel · ${commit.sha}';
    }
    final timeLabel = TimeOfDay.fromDateTime(date).format(context);
    return '$dateLabel · $timeLabel · ${commit.sha}';
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([lib, lib.updates]),
    builder: (context, _) {
      final operation = lib.updates?.operation(p.id);
      final now = DateTime.now();
      final s = lib.states[p.id]!;
      final platform = lib.device.host;
      final preview = p.gameDelivery?['androidPreview'] != null;
      final showAndroid = lib.device.android && p.packageId != null;
      final windows = platform == TargetPlatform.windows && lib.device.windows;
      final managed = windows && lib.device.windowsX64 && managedWindows(p);
      final desktopGame =
          managed ||
          (windows &&
              lib.device.windowsX64 &&
              p.gameDelivery?['windowsX64'] != null) ||
          (platform == TargetPlatform.macOS &&
              p.gameDelivery?['macosUniversal'] != null);
      final delivery =
          platform == TargetPlatform.android ||
              managed ||
              (platform == TargetPlatform.windows && !lib.device.windowsX64)
          ? null
          : GameDelivery.resolve(
              p,
              s.releaseError == null ? s.releases : const [],
              platform,
              dev,
            );
      final packageId = dev ? p.devPackageId ?? p.packageId : p.packageId;
      final installed = showAndroid ? lib.installed[packageId] : null;
      final rows = lib.commits
          .where(
            (entry) =>
                entry.project.activityKey == p.activityKey && entry.dev == dev,
          )
          .toList();
      final boundary = installedBoundary(rows, installedSha);
      final key = lib.updateKey(p, dev);
      final transfer = lib.downloads[key];
      final phase = transfer?['phase'];
      final status = AndroidTransfer.read(transfer);
      final transferActive = status != null;
      final otherTransfer = showAndroid
          ? AndroidTransfer.read(lib.downloads[lib.updateKey(p, !dev)])
          : null;
      final transferTag = transferActive
          ? (transfer?['releaseTag'] as String?)
          : null;
      final (
        :releases,
        :downloads,
        :compatible,
        :defaultRelease,
        :selectedRelease,
      ) = releaseChoices(
        dev,
      );
      final androidApp = lib.device.android && p.packageId != null;
      final release = transferActive
          ? releases
                .where((r) => AndroidTransfer.matchesRelease(r, transfer!))
                .firstOrNull
          : selectedRelease;
      final assets = downloads[release] ?? [];
      final prior = lib.updates?.rows
          .where(
            (r) =>
                r.item.id == p.id &&
                r.item.development == dev &&
                r.item.version == release?.version &&
                r.item.installed == installed &&
                !r.owned &&
                r.message != null,
          )
          .firstOrNull;
      final releaseUrl = transferTag != null && release == null
          ? '${p.githubUrl}/releases/tag/${Uri.encodeComponent(transferTag)}'
          : (release ?? selectedRelease)?.url;
      return Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: !widget.embedded,
          actions: [
            IconButton(
              tooltip: 'Refresh project',
              onPressed: refreshingDetails ? null : refreshDetails,
              icon: const Icon(Icons.refresh_rounded),
            ),
            IconButton(
              tooltip: 'Notification preferences',
              onPressed: notifications,
              icon: Icon(
                [
                      'stable',
                      'dev',
                      'failed',
                      'finished',
                    ].any((type) => lib.enabled(p, type))
                    ? Icons.notifications_active_outlined
                    : Icons.notifications_none_rounded,
              ),
            ),
            const SizedBox(width: 12),
          ],
        ),
        body: RefreshIndicator(
          onRefresh: refreshDetails,
          child: ListView(
            key: PageStorageKey('details-${p.id}-$dev'),
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(
              24,
              8,
              24,
              40 + MediaQuery.paddingOf(context).bottom,
            ),
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ProjectIconButton(
                    p,
                    size: 96,
                    onOpen: appLauncher(context, lib, p, dev: dev),
                  ),
                  const SizedBox(width: 20),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          p.name,
                          style: Theme.of(context).textTheme.headlineMedium,
                        ),
                        const SizedBox(height: 6),
                        Text(p.description),
                        if (showAndroid && installed != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(
                              transferActive && release == null
                                  ? 'Installed $installed'
                                  : lib.versionSummary(p, dev)!,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 28),
              if (lib.device.linux && !lib.device.android && !windows)
                LinuxInstall(p, key: ValueKey(p.id)),
              if (p.safeWebsite case final website?)
                Padding(
                  padding: const EdgeInsets.only(bottom: 20),
                  child: FilledButton.icon(
                    onPressed: () => open(website),
                    icon: const Icon(Icons.open_in_browser_rounded),
                    label: const Text('Open website'),
                  ),
                ),
              if (desktopGame) ...[
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: false, label: Text('Stable')),
                    ButtonSegment(value: true, label: Text('Development')),
                  ],
                  selected: {dev},
                  onSelectionChanged: operation != null
                      ? null
                      : (v) => selectChannel(v.first),
                ),
                const SizedBox(height: 20),
              ],
              if (managed) ...[
                if (lib.windowsAppFeed(p) && lib.windowsCatalog!.stale) ...[
                  Text(
                    lib.windowsCatalog!.lastCheck == null
                        ? 'Using bundled Windows releases. Reconnect and refresh to check again.'
                        : 'Saved Windows releases · last checked ${lib.windowsCatalog!.lastCheck!.toLocal().toString().substring(0, 16)}',
                  ),
                  TextButton(
                    onPressed: refreshingDetails ? null : refreshDetails,
                    child: const Text('Retry catalog'),
                  ),
                ],
                if (operation != null)
                  SharedUpdate(lib.updates!, operation)
                else
                  WindowsInstall(
                    key: ValueKey('windows-${p.id}'),
                    library: lib,
                    project: p,
                    dev: dev,
                  ),
                const SizedBox(height: 16),
              ] else if (windows && !lib.device.windowsX64) ...[
                const Notice('This Windows preview requires x64.'),
              ] else if (windows && p.id == 'core') ...[
                const Notice('Core is running on Windows x64.'),
              ] else if (delivery != null) ...[
                FilledButton.icon(
                  onPressed: busy ? null : () => open(delivery.url),
                  icon: const Icon(Icons.open_in_new_rounded),
                  label: Text(delivery.label),
                ),
                if (platform != TargetPlatform.iOS &&
                    p.linuxX64?['private'] == true)
                  const Text(
                    'Sign in to GitHub in your browser to download this private release.',
                  ),
                const SizedBox(height: 16),
                if (preview && platform == TargetPlatform.macOS)
                  const Text(
                    'Ad-hoc signed preview. This app is not notarized by Apple.',
                  ),
                if (preview && platform == TargetPlatform.windows)
                  const Text(
                    'Unsigned preview. Extract the ZIP before playing.',
                  ),
              ] else if (preview && !showAndroid && p.linuxX64 == null) ...[
                const Notice('This preview is available on Android only.'),
                const SizedBox(height: 16),
              ] else if (p.linuxX64 != null && !showAndroid) ...[
                Notice(
                  s.loading
                      ? 'Checking for compatible releases…'
                      : desktopGame
                      ? 'No verified download for this channel. Check GitHub access or try the other channel.'
                      : 'No verified build for this device.',
                ),
                const SizedBox(height: 16),
              ],
              if (windows &&
                  !desktopGame &&
                  lib.device.windowsX64 &&
                  p.id != 'core' &&
                  p.linuxX64 == null &&
                  !preview &&
                  p.safeWebsite == null)
                const Notice('No verified Windows build for this app.'),
              if (showAndroid) ...[
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: false, label: Text('Stable')),
                    ButtonSegment(value: true, label: Text('Development')),
                  ],
                  selected: {dev},
                  onSelectionChanged: operation != null
                      ? null
                      : (v) => selectChannel(v.first),
                ),
                if (otherTransfer != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      'Select ${dev ? 'Stable' : 'Development'} to manage this download.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                if (preview)
                  Notice(
                    !lib.supportsAndroidVersion(p)
                        ? 'This preview requires Android API ${p.gameDelivery!["androidPreview"]["minSdk"]} or newer.'
                        : p.id == 'shadow-strike-arena'
                        ? 'Choose Development for the test-signed APK. Version 0.4.0 uses a new key and cannot update 0.2 or 0.3 in place. Keep your existing copy to protect saved progress.'
                        : 'Choose Development for the test-signed Android preview. Keep your current copy if Android cannot update it.',
                  )
                else if (lib.device.android) ...[
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Automatic updates'),
                    subtitle: const Text(
                      'Check when Core opens or refreshes, download newer APKs, and ask Android to install them.',
                    ),
                    value: lib.autoUpdateEnabled(p, dev),
                    onChanged: (enabled) => lib.setAutoUpdate(p, dev, enabled),
                  ),
                  if (lib.autoUpdateErrors[lib.updateKey(p, dev)]
                      case final error?)
                    Notice(error),
                ],
                const SizedBox(height: 20),
                if (s.releaseError != null)
                  Notice(
                    s.releaseError!,
                    onRetry: lib.github.rateLimited
                        ? null
                        : () => lib.refreshProject(p),
                    onSignIn:
                        lib.device.secureStorage &&
                            lib.auth.configured &&
                            !lib.github.connected
                        ? signIn
                        : null,
                  ),
                if (s.loading && release == null && !transferActive)
                  const LinearProgressIndicator()
                else if (release == null && !transferActive) ...[
                  if (s.releaseError == null)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 20),
                      child: Text(
                        dev
                            ? 'No development release published yet.'
                            : 'No stable release published yet.',
                      ),
                    ),
                ] else if (release != null) ...[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          release.versionLabel,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            MaterialLocalizations.of(
                              context,
                            ).formatMediumDate(release.date.toLocal()),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          Text(
                            TimeOfDay.fromDateTime(
                              release.date.toLocal(),
                            ).format(context),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 12,
                    children: [
                      Text(
                        androidApp &&
                                !compatible.contains(release) &&
                                assets.isNotEmpty &&
                                !transferActive
                            ? 'Device compatibility unknown'
                            : release == s.latest(dev)
                            ? dev
                                  ? 'Latest development release'
                                  : 'Latest stable release'
                            : release == defaultRelease
                            ? 'Latest compatible release'
                            : 'Previous release',
                      ),
                      if (operation == null &&
                          downloads.length > 1 &&
                          !transferActive)
                        TextButton(
                          onPressed: busy ? null : chooseVersion,
                          child: const Text('Other versions'),
                        ),
                    ],
                  ),
                  if (dev && p.devPackageId == null && !preview)
                    const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: Text(
                        'Development builds may replace the stable app. Android checks package and signing compatibility.',
                      ),
                    ),
                  const SizedBox(height: 20),
                ],
                if (prior != null && status == null) Text(prior.message!),
                // The Android job outlives GitHub metadata, including a rolling tag.
                if (operation != null)
                  SharedUpdate(lib.updates!, operation)
                else if (status != null)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (release == null)
                        const Padding(
                          padding: EdgeInsets.only(bottom: 8),
                          child: Text(
                            'Version details unavailable for this download.',
                          ),
                        ),
                      LinearProgressIndicator(
                        color: CoreColors.blue,
                        value: status.progress,
                      ),
                      const SizedBox(height: 8),
                      Text(status.label),
                      if (phase == 'downloading' &&
                          transfer?['needsAccess'] == true)
                        const Text('Reconnect GitHub to resume this download.'),
                      if (transfer?['installError'] case final String error)
                        Notice(error),
                      PairedActions(
                        stack: true,
                        children: [
                          if (status.recover case final label?)
                            FilledButton.icon(
                              onPressed: busy
                                  ? null
                                  : () => action(() async {
                                      await lib.resumeDownload(key);
                                    }),
                              icon: Icon(
                                transfer?['recovery'] == 'paused'
                                    ? Icons.play_arrow_rounded
                                    : Icons.refresh_rounded,
                              ),
                              label: Text(label),
                            ),
                          if (phase == 'ready')
                            FilledButton.icon(
                              onPressed: busy
                                  ? null
                                  : () => action(
                                      () async {
                                        await lib.device.install(key);
                                        await lib.pollDevice();
                                      },
                                      releaseUrl: releaseUrl,
                                      packageId: packageId,
                                    ),
                              icon: const Icon(Icons.install_mobile_rounded),
                              label: const Text('Install downloaded APK'),
                            ),
                          TextButton(
                            onPressed: busy
                                ? null
                                : () => action(() => lib.cancelDownload(key)),
                            child: Text(
                              phase == 'downloading'
                                  ? 'Cancel download'
                                  : phase == 'installing'
                                  ? 'Cancel installation'
                                  : 'Dismiss download',
                            ),
                          ),
                        ],
                      ),
                    ],
                  )
                else if (release != null) ...[
                  if (phase == 'failed')
                    const Notice(
                      'Download failed. Check your connection and try again.',
                    ),
                  if (lib.device.android && assets.isEmpty)
                    const Notice('No APK for this device is available.'),
                  FilledButton.icon(
                    onPressed: busy
                        ? null
                        : assets.isEmpty
                        ? () => open(release.url)
                        : () => download(release, assets, packageId, key),
                    icon: const Icon(Icons.download_rounded),
                    label: Text(
                      busy
                          ? 'Please wait…'
                          : assets.isEmpty
                          ? 'View release on GitHub'
                          : release.installLabel(installed),
                    ),
                  ),
                ],
                if (release != null) ...[
                  if (operation == null &&
                      !preview &&
                      installed != null &&
                      packageId != null)
                    TextButton.icon(
                      onPressed: () =>
                          action(() => lib.device.uninstall(packageId)),
                      icon: const Icon(Icons.delete_outline_rounded),
                      label: const Text('Uninstall'),
                    ),
                  const SizedBox(height: 28),
                  Text(
                    'Changelog',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 12),
                  SelectionArea(
                    child: MarkdownBody(
                      data: release.notes.isEmpty
                          ? 'No release notes were provided.'
                          : release.notes,
                      styleSheet: MarkdownStyleSheet(
                        p: Theme.of(context).textTheme.bodyMedium,
                        listBullet: Theme.of(context).textTheme.bodyMedium,
                        a: TextStyle(
                          color: Theme.of(context).colorScheme.primary,
                        ),
                      ),
                      onTapLink: (text, href, title) {
                        if (href != null) {
                          open(Uri.parse(release.url).resolve(href).toString());
                        }
                      },
                    ),
                  ),
                ],
                const SizedBox(height: 28),
              ],
              const Divider(),
              const SizedBox(height: 20),
              if (catalogOnly)
                TextButton.icon(
                  onPressed: () {
                    setState(() => historyRequested = true);
                    initialRefresh = loadProject();
                  },
                  icon: const Icon(Icons.history_rounded),
                  label: const Text('Load GitHub activity'),
                )
              else ...[
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Build activity',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Refresh build activity',
                      onPressed: s.loading ? null : () => lib.refreshBuilds(p),
                      icon: const Icon(Icons.refresh_rounded),
                    ),
                  ],
                ),
                BuildActivity(
                  reload: () => lib.refreshBuilds(p),
                  builder: (_) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (s.buildError != null)
                        Notice(
                          s.buildError!,
                          onRetry: lib.github.rateLimited
                              ? null
                              : () => lib.refreshProject(p),
                          onSignIn:
                              lib.device.secureStorage &&
                                  lib.auth.configured &&
                                  !lib.github.connected
                              ? signIn
                              : null,
                        ),
                      if (s.runs.isEmpty && !s.loading && s.buildError == null)
                        const Text('No recent workflow runs.'),
                      if (s.loading)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 8),
                          child: LinearProgressIndicator(),
                        ),
                      ...buildActivity(s),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),
              TextButton.icon(
                onPressed: () => open(
                  Uri.parse('${p.githubUrl}/actions')
                      .replace(
                        queryParameters: p.distributionBranch == null
                            ? null
                            : {'query': 'branch:${p.distributionBranch}'},
                      )
                      .toString(),
                ),
                icon: const Icon(Icons.open_in_new_rounded, size: 18),
                label: const Text('Open GitHub Actions'),
              ),
              TextButton(
                onPressed: () => open(p.sourceUrl),
                child: Text(p.repository),
              ),
              if (!lib.github.connected &&
                  lib.device.secureStorage &&
                  lib.auth.configured)
                TextButton.icon(
                  onPressed: busy ? null : signIn,
                  icon: const Icon(Icons.login_rounded, size: 18),
                  label: const Text('Sign in to GitHub'),
                ),
              TextButton.icon(
                onPressed: busy ? null : access,
                icon: const Icon(Icons.key_rounded, size: 18),
                label: Text(
                  lib.github.connected
                      ? 'Manage GitHub access'
                      : 'Connect GitHub token',
                ),
              ),
              if (lib.deviceError != null) Notice(lib.deviceError!),
              if (!catalogOnly) ...[
                if (s.checked != null)
                  Center(
                    child: Text(
                      'Last synced ${s.checked!.toLocal().toString().substring(0, 16)}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                const SizedBox(height: 28),
                const Divider(),
                const SizedBox(height: 20),
                Text(
                  dev ? 'Recent development commits' : 'Recent commits',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                if (lib.commitsErrors[lib.commitKey(p, dev)] case final error?)
                  Text(error, style: Theme.of(context).textTheme.bodySmall),
                if (lib.commitsLoading.contains(lib.commitKey(p, dev)))
                  const LinearProgressIndicator(),
                if (!lib.commitsLoading.contains(lib.commitKey(p, dev)) &&
                    rows.isEmpty)
                  const Text('No recent commits available.'),
                for (final (index, commit) in rows.indexed) ...[
                  if (index == boundary)
                    Row(
                      children: [
                        const Expanded(child: Divider()),
                        Flexible(
                          flex: 4,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            child: Text(
                              'Not installed ↑',
                              semanticsLabel:
                                  'Changes above are not installed. Installed commit follows.',
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.labelSmall
                                  ?.copyWith(
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.primary,
                                  ),
                            ),
                          ),
                        ),
                        const Expanded(child: Divider()),
                      ],
                    ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: commitIndicator(s.commitStatus(commit, target)),
                    minLeadingWidth: 20,
                    title: Text(commit.title),
                    subtitle: Text(commitSubtitle(context, commit, now)),
                    trailing: const Icon(Icons.open_in_new_rounded, size: 18),
                    onTap: () => open(commit.url),
                  ),
                ],
                if (rows.isNotEmpty &&
                    (lib.commitsHasMore[lib.commitKey(p, dev)] ??
                        rows.length % 5 == 0))
                  Center(
                    child: TextButton(
                      onPressed:
                          lib.commitsLoading.contains(lib.commitKey(p, dev))
                          ? null
                          : () =>
                                lib.refreshCommits(p, dev: dev, loadMore: true),
                      child: const Text('Load more commits'),
                    ),
                  ),
              ],
            ],
          ),
        ),
      );
    },
  );
}

class Notice extends StatelessWidget {
  const Notice(this.text, {super.key, this.onRetry, this.onSignIn});
  final String text;
  final VoidCallback? onRetry;
  final VoidCallback? onSignIn;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (onSignIn == null)
          Text(
            text,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          )
        else
          InkWell(
            onTap: onSignIn,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text(
                '$text Tap to sign in to GitHub.',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.error,
                  decoration: TextDecoration.underline,
                ),
              ),
            ),
          ),
        if (onRetry != null)
          TextButton(onPressed: onRetry, child: const Text('Retry')),
      ],
    ),
  );
}

Future<String?> askForGitHubToken(
  BuildContext context,
  Library lib,
  void Function(String) message,
) async {
  final controller = TextEditingController();
  final token = await showDialog<String>(
    context: context,
    builder: (context) => CoreActionDialog(
      title: const Text('GitHub access'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              lib.device.secureStorage
                  ? 'Use a fine-grained token for selected repositories. Private releases need read access to Contents. Add read access to Actions only for build logs. It is stored in this device\'s secure storage.'
                  : 'Tokens in this browser preview are held in memory for this session only. Log downloads may require the desktop or Android app.',
            ),
            const SizedBox(height: 16),
            TextField(
              controller: controller,
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(labelText: 'GitHub token'),
            ),
            TextButton(
              onPressed: () => lib.device
                  .open(
                    'https://github.com/settings/personal-access-tokens/new',
                  )
                  .catchError((Object e) {
                    message('Could not open GitHub.');
                  }),
              child: const Text('Create a token on GitHub'),
            ),
          ],
        ),
      ),
      actions: [
        if (lib.github.connected)
          TextButton(
            onPressed: () => Navigator.pop(context, ''),
            child: const Text('Disconnect'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            if (controller.text.trim().isNotEmpty) {
              Navigator.pop(context, controller.text.trim());
            }
          },
          child: const Text('Connect'),
        ),
      ],
    ),
  );
  // Dispose after the dialog's exit transition has released its text field.
  await Future<void>.delayed(const Duration(milliseconds: 250));
  controller.dispose();
  return token;
}
