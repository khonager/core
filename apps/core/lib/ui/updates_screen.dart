import 'app_status.dart';

import 'dart:ui' show PointerDeviceKind;

import 'package:material_ui/material_ui.dart';

import 'paired_actions.dart';

import '../data/update_queue.dart';
import 'theme.dart';
import '../data/android_updates.dart';
import 'details_screen.dart';

class UpdatesScreen extends StatefulWidget {
  const UpdatesScreen({super.key, required this.source})
    : shared = null,
      menu = null;
  UpdatesScreen.shared(UpdateQueue queue, {super.key, this.menu})
    : shared = queue,
      source = queue.source;
  final UpdateSource source;
  final UpdateQueue? shared;
  final Widget? menu;
  @override
  State<UpdatesScreen> createState() => _UpdatesScreenState();
}

class _UpdatesScreenState extends State<UpdatesScreen>
    with WidgetsBindingObserver {
  AndroidUpdates? get android =>
      widget.source is AndroidUpdates ? widget.source as AndroidUpdates : null;
  late final queue = widget.shared ?? UpdateQueue(widget.source, confirm);

  final nextAction = FocusNode(debugLabel: 'Next Deck update');
  void schedule([UpdateRow? row]) {
    queue.start(row);
    if (!queue.allowAppend) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      final target = nextAction.context;
      if (target != null && target.mounted && nextAction.canRequestFocus) {
        nextAction.requestFocus();
        Scrollable.ensureVisible(target, alignment: 0.5);
      }
    });
  }

  late String previousJobs;
  String get jobs =>
      android?.library.downloads.entries
          .where(
            (e) => const {
              'ready',
              'downloading',
              'installing',
            }.contains(e.value['phase']),
          )
          .map((e) => '${e.key}:${e.value['transferId']}:${e.value['phase']}')
          .join('|') ??
      '';
  void syncTransfers() {
    final next = jobs;
    if (next == previousJobs) return;
    previousJobs = next;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !queue.busy) queue.scan(refresh: false);
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    previousJobs = jobs;
    android?.library.addListener(syncTransfers);
    // A details page can still be listening while this route is built.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !queue.busy) queue.scan();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !queue.busy) {
      queue.scan(refresh: false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    nextAction.dispose();
    android?.library.removeListener(syncTransfers);
    if (widget.shared == null) queue.dispose();
    super.dispose();
  }

  Future<bool> confirm(String title, String message, String action) async {
    if (!mounted) return false;
    return await showDialog<bool>(
          context: context,
          builder: (context) => CoreActionDialog(
            title: Text(title),
            content: Text(message),
            actions: [
              TextButton(
                autofocus: true,
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(action),
              ),
            ],
          ),
        ) ??
        false;
  }

  ButtonStyle get buttonStyle => ButtonStyle(
    minimumSize: const WidgetStatePropertyAll(Size(88, 48)),
    side: WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.focused)
          ? const BorderSide(color: CoreColors.blue, width: 3)
          : null,
    ),
  );

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([queue, android?.library]),
    builder: (context, _) => Scaffold(
      bottomNavigationBar: widget.menu,
      appBar: AppBar(
        title: const Text('Updates'),
        actions: [
          IconButton(
            tooltip: 'Check for updates',
            onPressed: queue.busy ? null : () => queue.scan(),
            icon: const Icon(Icons.refresh_rounded),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 820),
            child: content(context),
          ),
        ),
      ),
    ),
  );

  Widget content(BuildContext context) {
    final rows = queue.rows
        .where(
          (r) =>
              queue.running ||
              r.stage != UpdateStage.done && android?.completed(r.item) != true,
        )
        .toList();
    if (android case final phone?) {
      for (final item in phone.ongoing) {
        if (!rows.any((r) => r.item.id == item.id)) rows.add(UpdateRow(item));
      }
    }
    final warning = queue.warning;
    final advisory = widget.source.advisory;
    if (rows.isEmpty) {
      final loading = queue.scanning;
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(30),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (loading)
                const CircularProgressIndicator()
              else
                Icon(
                  warning == null
                      ? Icons.check_circle_outline_rounded
                      : Icons.cloud_off_rounded,
                  color: warning == null ? CoreColors.green : CoreColors.muted,
                  size: 56,
                ),
              const SizedBox(height: 18),
              Text(
                loading
                    ? 'Checking for updates…'
                    : warning == null
                    ? 'You’re up to date'
                    : 'Check incomplete',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              if (!loading) ...[
                const SizedBox(height: 8),
                Text(
                  warning ?? 'No updates for your installed apps and games.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                FilledButton(
                  autofocus: true,
                  style: buttonStyle,
                  onPressed: () => queue.scan(),
                  child: Text(warning != null ? 'Try again' : 'Check again'),
                ),
              ],
            ],
          ),
        ),
      );
    }
    final done = rows.where((r) => r.stage == UpdateStage.done).length;
    final waiting = rows.where((r) => r.stage == UpdateStage.queued).length;
    final running = queue.running;
    final title = queue.scanning
        ? 'Checking…'
        : running
        ? '$done updated'
        : queue.count == 0
        ? 'Update status'
        : queue.count == 1
        ? '1 update available'
        : '${queue.count} updates available';
    final behavior = ScrollConfiguration.of(context);
    return ScrollConfiguration(
      behavior: behavior.copyWith(
        dragDevices: {
          ...behavior.dragDevices,
          PointerDeviceKind.touch,
          PointerDeviceKind.mouse,
        },
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 36),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 12,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleLarge),
                if (running && waiting > 0)
                  TextButton(
                    onPressed: queue.cancelAll,
                    style: buttonStyle,
                    child: const Text('Cancel all'),
                  ),
                if (queue.allowAppend
                    ? (running || queue.count > 0)
                    : !running && queue.count > 0)
                  FilledButton(
                    style: buttonStyle,
                    onPressed: queue.canStartAll ? () => schedule() : null,
                    child: const Text('Update all'),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            if (queue.scanning) const LinearProgressIndicator(),
            if (advisory != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Text(advisory),
              ),
            if (warning != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Text(warning),
              ),
            DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: .65),
                borderRadius: BorderRadius.circular(22),
              ),
              child: Column(
                children: [
                  for (final r in rows) ...[
                    if (r != rows.first)
                      const Divider(height: 1, indent: 16, endIndent: 16),
                    row(
                      context,
                      r,
                      rows.firstWhere(
                            (v) => v.eligible,
                            orElse: () => rows.first,
                          ) ==
                          r,
                    ),
                  ],
                ],
              ),
            ),
            if (rows.any(
                  (r) => r.item.self && r.stage != UpdateStage.restart,
                ) &&
                rows.length > 1)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Text(
                  queue.allowAppend && queue.active?.item.self == true
                      ? 'Core is updating. Queued games will follow before restart.'
                      : 'Core updates last.',
                  textAlign: TextAlign.center,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget row(BuildContext context, UpdateRow r, bool first) {
    final item = r.item;
    final text = Theme.of(context).textTheme;
    final phone = android;
    final project = phone?.projectFor(item);
    void open() {
      if (phone == null ||
          project == null ||
          phone.projectFor(item) != project) {
        return;
      }
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => DetailsScreen(
            project: project,
            library: phone.library,
            initialDevelopment: item.development,
          ),
        ),
      );
    }

    final live = r.owned ? null : phone?.live(item);
    final external = live != null && !(live.phase == 'ready' && r.eligible);
    final status = live?.transfer.label ?? r.label;
    final bytes = live?.transfer.progress;
    final active = identical(queue.active, r);
    final busy = live != null || active && r.stage != UpdateStage.review;
    final signal = phone != null && project != null
        ? AppStatus.resolve(phone.library, project, item.development)
        : null;
    final tint = signal == null
        ? null
        : (busy && live == null ? AppTone.transfer : signal.tone).color(
            context,
          );
    final version = '${item.installed} to ${item.version}';
    final versionLabel = Tooltip(
      message: version,
      excludeFromSemantics: true,
      child: Text(
        version,
        semanticsLabel: version,
        style: text.bodySmall?.copyWith(color: tint),
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.ellipsis,
      ),
    );
    final channel = item.development ? 'Development' : 'Stable';
    final size = item.bytes;
    final cancel =
        r.stage == UpdateStage.queued ||
        (active && queue.current?.canCancel == true);
    final command = active ? queue.current?.reviewAction : null;
    final actions = <Widget>[
      if (external && live.phase == 'downloading') ...[
        if (live.transfer.recover case final retry?)
          TextButton(
            style: buttonStyle,
            onPressed: () {
              if (phone?.live(item)?.job == live.job) {
                phone!.library.resumeDownload(live.key);
              }
            },
            child: Text(retry),
          ),
        TextButton(
          style: buttonStyle,
          onPressed: () async {
            if (phone?.live(item)?.job != live.job ||
                phone?.live(item)?.phase != 'downloading') {
              return;
            }
            await phone!.library.cancelDownload(live.key);
          },
          child: const Text('Cancel'),
        ),
      ] else if (external)
        TextButton(
          style: buttonStyle,
          onPressed: open,
          child: const Text('Review'),
        )
      else if (r.eligible)
        FilledButton.tonal(
          focusNode: queue.allowAppend && first ? nextAction : null,
          autofocus: first && queue.canSchedule,
          style: buttonStyle.copyWith(
            backgroundColor: WidgetStatePropertyAll(
              !queue.canSchedule
                  ? CoreColors.surface
                  : tint?.withValues(alpha: .09) ?? const Color(0xffdeebdd),
            ),
            foregroundColor: WidgetStatePropertyAll(
              !queue.canSchedule
                  ? CoreColors.muted
                  : tint ?? const Color(0xff245438),
            ),
          ),
          onPressed: queue.canSchedule ? () => schedule(r) : null,
          child: Text(r.stage == UpdateStage.ready ? 'Update' : 'Retry'),
        ),
      if (command != null)
        FilledButton(
          autofocus: true,
          onPressed: queue.current!.approve,
          style: buttonStyle,
          child: Text(command),
        ),
      if (cancel)
        TextButton(
          style: buttonStyle,
          focusNode: queue.allowAppend && first && queue.count == 0
              ? nextAction
              : null,
          autofocus: queue.allowAppend && first && queue.count == 0,
          onPressed: () => queue.cancel(r),
          child: const Text('Cancel'),
        ),
      if (r.stage == UpdateStage.done)
        const Icon(Icons.check_circle_rounded, color: CoreColors.green),
    ];
    final action = actions.length == 2
        ? PairedActions(children: actions)
        : Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: actions,
          );
    final icon = item.icon;
    final fallback = Center(
      child: Text(
        item.title.characters.firstOrNull ?? '•',
        style: text.titleLarge,
      ),
    );
    return InkWell(
      onTap: project == null ? null : open,
      child: Padding(
        key: ValueKey('update-${item.id}'),
        padding: const EdgeInsets.all(16),
        child: LayoutBuilder(
          builder: (context, box) {
            final narrow =
                box.maxWidth < 480 ||
                command != null ||
                actions.length == 2 ||
                MediaQuery.textScalerOf(context).scale(14) > 20;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(13),
                      child: ColoredBox(
                        color: CoreColors.surface,
                        child: SizedBox.square(
                          dimension: 50,
                          child: icon == null
                              ? fallback
                              : Image.asset(
                                  icon,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, e, s) => fallback,
                                ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(item.title, style: text.titleMedium),
                          if (!narrow) versionLabel,
                          Text(
                            size == null
                                ? channel
                                : '$channel · ${updateSize(size)}',
                            style: text.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    if (!narrow) ...[const SizedBox(width: 12), action],
                  ],
                ),
                if (actions.length == 2) ...[
                  const SizedBox(height: 10),
                  versionLabel,
                  const SizedBox(height: 8),
                  action,
                ] else if (narrow) ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(child: versionLabel),
                      const SizedBox(width: 8),
                      // Keep individual updates on the same line as the version.
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: box.maxWidth * .8,
                        ),
                        child: action,
                      ),
                    ],
                  ),
                ],
                if (busy)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: LinearProgressIndicator(
                      value: live == null ? r.progress : live.transfer.progress,
                      color: tint ?? CoreColors.green,
                      backgroundColor: CoreColors.surface,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                if (status != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      bytes != null &&
                              size != null &&
                              live?.phase == 'downloading'
                          ? '$status · ${updateSize((size * bytes).round())} of ${updateSize(size)}'
                          : status,
                      semanticsLabel: status,
                      style: text.bodySmall?.copyWith(
                        color:
                            tint ??
                            (r.stage == UpdateStage.failed
                                ? CoreColors.red
                                : CoreColors.muted),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// The normal detail route observes the same row, including queued work
/// and deferred OS consent. It never submits another native operation.
class SharedUpdate extends StatelessWidget {
  const SharedUpdate(this.queue, this.row, {super.key, this.cancelFocus});
  final FocusNode? cancelFocus;
  final UpdateQueue queue;
  final UpdateRow row;

  @override
  Widget build(BuildContext context) {
    final active = identical(row, queue.active);
    final run = active ? queue.current : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (active && run?.reviewAction == null)
          LinearProgressIndicator(value: row.progress),
        Text(
          '${row.item.development ? 'Development' : 'Stable'} · ${row.item.version}',
        ),
        Text(row.label ?? 'Checking…'),
        PairedActions(
          children: [
            if (run?.reviewAction case final label?)
              FilledButton(onPressed: run!.approve, child: Text(label)),
            if (row.stage == UpdateStage.queued || run?.canCancel == true)
              TextButton(
                focusNode: cancelFocus,
                onPressed: () => queue.cancel(row),
                child: const Text('Cancel'),
              ),
          ],
        ),
      ],
    );
  }
}
