import 'app_status.dart';

import 'dart:async';

import 'android_transfer.dart';
import 'desktop_filter.dart';
import 'windows_install_stub.dart' if (dart.library.io) 'windows_install.dart';

import 'package:material_ui/material_ui.dart';

import '../data/library.dart';
import '../domain/project.dart';
import 'details_screen.dart';
import 'linux_install.dart';
import 'open_app.dart';
import 'theme.dart';

enum AppSort { lastUpdate, category, name }

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({
    super.key,
    required this.library,
    this.onGames,
    this.filter,
    this.linuxGames,
  });
  final Library library;
  final DesktopFilter? filter;
  final Iterable<Project> Function()? linuxGames;
  final void Function(Project?)? onGames;
  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen>
    with WidgetsBindingObserver {
  final search = TextEditingController();
  late final filter = widget.filter ?? DesktopFilter(library: widget.library);
  bool scanned = false;
  bool? scannedConnected;

  void checkOffline() async {
    final lib = widget.library;
    if (!lib.device.windowsX64 || lib.projects.isEmpty) return;
    if (scanned && scannedConnected == lib.github.connected) return;
    scannedConnected = lib.github.connected;
    scanned = true;
    final installed = await offlineWindowsTitles(lib);
    if (mounted && scanned) setState(() => filter.installedWindows = installed);
  }

  Timer? _enabledCheck, _buildCheck;
  bool _checkingBuilds = false;
  Future<void> _checkBuilds() async {
    final lib = widget.library;
    if (_checkingBuilds ||
        !lib.autoForeground ||
        lib.github.lowBudget ||
        lib.github.rateLimited) {
      return;
    }
    _checkingBuilds = true;
    try {
      var remaining = lib.github.connected ? 6 : 2;
      for (final p in lib.projects.toList()) {
        if (!mounted ||
            !lib.autoForeground ||
            lib.github.lowBudget ||
            lib.github.rateLimited) {
          break;
        }
        final s = lib.states[p.id];
        if (p.packageId == null || s == null || s.loading) continue;
        final dev = AppStatus.displayDevelopment(lib, p);
        final run = AppStatus.current(p, s, dev);
        final running = run?.status == BuildStatus.running;
        if (!running &&
            (!s.cachedRuns ||
                lib.installed[dev
                        ? p.devPackageId ?? p.packageId
                        : p.packageId] ==
                    null)) {
          continue;
        }
        if (remaining-- <= 0) break;
        await lib.refreshProject(
          p,
          automatic: !running,
          force: false,
          prepareUpdates: false,
        );
      }
    } finally {
      _checkingBuilds = false;
    }
  }

  Future<void> _resumeChecks() async {
    final lib = widget.library;
    await lib.pollDevice();
    if (mounted && lib.autoForeground) await lib.checkEnabledUpdates();
  }

  void _schedule(bool active) {
    if (!widget.library.device.android) return;
    widget.library.autoForeground = active;
    _enabledCheck?.cancel();
    _buildCheck?.cancel();
    if (active) {
      _buildCheck = Timer.periodic(
        Duration(minutes: widget.library.github.connected ? 2 : 10),
        (_) => unawaited(_checkBuilds()),
      );
      _enabledCheck = Timer.periodic(
        const Duration(minutes: 15),
        (_) => unawaited(_resumeChecks()),
      );
    }
  }

  Project? selected;
  AppSort sort = AppSort.lastUpdate;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.library.addListener(checkOffline);
    _schedule(
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed,
    );
    checkOffline();
    if (widget.library.device.android) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_checkBuilds());
      });
    }
  }

  @override
  void dispose() {
    _enabledCheck?.cancel();
    _buildCheck?.cancel();
    widget.library.removeListener(checkOffline);
    search.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _schedule(state == AppLifecycleState.resumed);
    if (state == AppLifecycleState.resumed) {
      scanned = false;
      checkOffline();
      unawaited(_resumeChecks());
      if (widget.library.device.android) unawaited(_checkBuilds());
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.linuxGames == null
        ? widget.library
        : Listenable.merge([widget.library, widget.library.gameCatalog]),
    builder: (context, _) => LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 900;
        final query = search.text.trim().toLowerCase();
        final device = widget.library.device;
        final desktop = !device.android;
        final managed = {
          for (final p in widget.linuxGames?.call() ?? const <Project>[])
            p.id: p,
        };
        final projects = {
          for (final p in widget.library.projects) p.id: p,
          ...managed,
        }.values.toList();
        final items = projects
            .where(
              (p) =>
                  !desktop ||
                  filter.accepts(p, device, deck: widget.onGames != null),
            )
            .where(
              (p) => '${p.name} ${p.description}'.toLowerCase().contains(query),
            )
            .toList();
        final catalogOrder = {
          for (var i = 0; i < projects.length; i++) projects[i].id: i,
        };
        items.sort((a, b) {
          final byName = a.name.toLowerCase().compareTo(b.name.toLowerCase());
          switch (sort) {
            case AppSort.name:
              return byName;
            case AppSort.category:
              final byCategory = a.category.toLowerCase().compareTo(
                b.category.toLowerCase(),
              );
              return byCategory != 0 ? byCategory : byName;
            case AppSort.lastUpdate:
              final aDate =
                  widget.library.states[a.id]?.releases.firstOrNull?.date;
              final bDate =
                  widget.library.states[b.id]?.releases.firstOrNull?.date;
              if (aDate == null) {
                return bDate == null
                    ? catalogOrder[a.id]!.compareTo(catalogOrder[b.id]!)
                    : 1;
              }
              if (bDate == null) return -1;
              final byDate = bDate.compareTo(aDate);
              return byDate != 0
                  ? byDate
                  : catalogOrder[a.id]!.compareTo(catalogOrder[b.id]!);
          }
        });
        final list = Scaffold(
          body: SafeArea(
            child: RefreshIndicator(
              onRefresh: widget.library.refresh,
              child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(24, 24, 24, 12),
                    sliver: SliverToBoxAdapter(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'Core',
                                  style: Theme.of(
                                    context,
                                  ).textTheme.headlineLarge,
                                ),
                              ),
                              if (widget.onGames != null)
                                IconButton(
                                  autofocus: true,
                                  tooltip: 'Back to library',
                                  onPressed: () => widget.onGames!(null),
                                  icon: const Icon(Icons.arrow_back_rounded),
                                ),
                              PopupMenuButton<AppSort>(
                                tooltip: 'Sort apps',
                                icon: const Icon(Icons.sort_rounded),
                                initialValue: sort,
                                onSelected: (value) =>
                                    setState(() => sort = value),
                                itemBuilder: (context) => const [
                                  PopupMenuItem(
                                    value: AppSort.lastUpdate,
                                    child: Text('Last update'),
                                  ),
                                  PopupMenuItem(
                                    value: AppSort.category,
                                    child: Text('Category'),
                                  ),
                                  PopupMenuItem(
                                    value: AppSort.name,
                                    child: Text('Name'),
                                  ),
                                ],
                              ),
                              IconButton(
                                onPressed: widget.library.refreshing
                                    ? null
                                    : widget.library.refresh,
                                tooltip: 'Refresh library',
                                icon: widget.library.refreshing
                                    ? const SizedBox.square(
                                        dimension: 20,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Icon(Icons.refresh_rounded),
                              ),
                            ],
                          ),
                          if (desktop)
                            CatalogFilters(
                              filter,
                              () => setState(() {
                                selected = null;
                              }),
                              known: filter.known(device),
                            ),
                          SizedBox(height: desktop ? 8 : 24),
                          TextField(
                            controller: search,
                            onChanged: (_) => setState(() {}),
                            decoration: InputDecoration(
                              hintText: desktop
                                  ? 'Search library'
                                  : 'Search your apps',
                              prefixIcon: const Icon(Icons.search_rounded),
                              suffixIcon: query.isEmpty
                                  ? null
                                  : IconButton(
                                      tooltip: 'Clear search',
                                      onPressed: () {
                                        search.clear();
                                        setState(() {});
                                      },
                                      icon: const Icon(Icons.close_rounded),
                                    ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          if (widget.library.error != null)
                            Text(widget.library.error!),
                          if (widget.library.refreshNotice != null)
                            Text(widget.library.refreshNotice!),
                        ],
                      ),
                    ),
                  ),
                  if (projects.isEmpty && widget.library.error == null)
                    const SliverFillRemaining(
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (items.isEmpty)
                    const SliverFillRemaining(
                      hasScrollBody: false,
                      child: Center(
                        child: Text(
                          'No results. Adjust the search or filters.',
                        ),
                      ),
                    )
                  else
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
                      sliver: SliverList.builder(
                        itemCount: items.length,
                        itemBuilder: (context, index) {
                          final p = items[index];
                          final s = widget.library.states[p.id];
                          final lib = widget.library;
                          final android =
                              device.android &&
                              p.packageId != null &&
                              s != null;
                          final dev = android
                              ? AppStatus.displayDevelopment(lib, p)
                              : false;
                          return AppRow(
                            signal: android
                                ? AppStatus.resolve(lib, p, dev)
                                : null,
                            project: p,
                            state: s ?? ProjectState(),
                            versions: [
                              if (desktop)
                                filter.label(
                                  p,
                                  device,
                                  deck: widget.onGames != null,
                                ),
                              if (s != null && !managed.containsKey(p.id))
                                for (final dev in [false, true])
                                  if (widget.library.versionSummary(
                                        p,
                                        dev,
                                        platform: Theme.of(context).platform,
                                      )
                                      case final summary?)
                                    '${dev ? 'Dev' : 'Stable'}: ${android ? summary.replaceFirst(' · Update available', '') : summary}',
                            ],
                            transfer: android
                                ? lib.downloads[lib.updateKey(p, dev)]
                                : null,
                            selected: wide && selected?.id == p.id,
                            onOpen: appLauncher(context, widget.library, p),
                            onTap: () {
                              if (widget.onGames != null &&
                                  managed.containsKey(p.id)) {
                                widget.onGames!(p);
                              } else if (wide) {
                                setState(() => selected = p);
                              } else {
                                Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => DetailsScreen(
                                      project: p,
                                      library: widget.library,
                                    ),
                                  ),
                                );
                              }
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
        if (!wide) return list;
        return Row(
          children: [
            SizedBox(width: 390, child: list),
            const VerticalDivider(width: 1),
            Expanded(
              child: selected == null || !items.any((p) => p.id == selected?.id)
                  ? const Scaffold(
                      body: Center(
                        child: Text('Choose an app to explore its releases.'),
                      ),
                    )
                  : DetailsScreen(
                      key: ValueKey(selected!.id),
                      project: selected!,
                      library: widget.library,
                      embedded: true,
                    ),
            ),
          ],
        );
      },
    ),
  );
}

class AppRow extends StatelessWidget {
  const AppRow({
    super.key,
    required this.project,
    required this.state,
    required this.onTap,
    this.onOpen,
    this.versions = const [],
    this.transfer,
    this.signal,
    this.selected = false,
  });
  final Project project;
  final List<String> versions;
  final ProjectState state;
  final VoidCallback onTap;
  final VoidCallback? onOpen;
  final Map<String, dynamic>? transfer;
  final AppStatus? signal;
  final bool selected;
  @override
  Widget build(BuildContext context) {
    final status = AndroidTransfer.read(transfer);
    final label = signal?.label ?? status?.label ?? state.label;
    final color =
        signal?.tone.color(context) ??
        (status != null ? CoreColors.blue : CoreColors.status(state.status));
    return Semantics(
      button: true,
      label: '${project.name}. $label',
      child: Material(
        color: selected ? CoreColors.surface : Colors.transparent,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(20),
          splashFactory: InkRipple.splashFactory,
          child: Padding(
            padding: const EdgeInsets.only(top: 20),
            child: Column(
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    ProjectIconButton(
                      project,
                      onOpen: onOpen,
                      onDetails: onTap,
                    ),
                    const SizedBox(width: 18),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            project.name,
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            project.description,
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            project.category,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          ValueListenableBuilder<String?>(
                            valueListenable: linuxProgress(project.id),
                            builder: (context, status, _) => status == null
                                ? const SizedBox.shrink()
                                : Text(
                                    status,
                                    style: const TextStyle(
                                      color: CoreColors.blue,
                                    ),
                                  ),
                          ),
                          if (status != null ||
                              (signal != null &&
                                  (signal!.tone != AppTone.neutral ||
                                      signal!.awaiting)))
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                label,
                                style: Theme.of(
                                  context,
                                ).textTheme.bodySmall?.copyWith(color: color),
                              ),
                            ),
                          for (final version in versions)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                version,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 4),
                  ],
                ),
                const SizedBox(height: 20),
                Tooltip(
                  message: label,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: status != null
                        ? LinearProgressIndicator(
                            minHeight: 3,
                            color: color,
                            backgroundColor: CoreColors.surface,
                            value: status.progress,
                          )
                        : Container(height: 3, color: color),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
