import 'paired_actions.dart';
import '../data/windows_snapshot.dart';
import 'dart:io';
import 'package:material_ui/material_ui.dart';
import '../domain/project.dart';
import '../data/library.dart';
import '../data/linux_download.dart' show LinuxBuild;
import '../data/windows_games.dart';
import '../data/windows_updates.dart';
import 'windows_storage.dart';

export 'windows_storage.dart' show showInstallationFolders;

bool managedWindows(Project p) => WindowsGames.localItem(p) != null;

class WindowsInstall extends StatefulWidget {
  const WindowsInstall({
    super.key,
    required this.project,
    required this.library,
    required this.dev,
    this.manager,
  });
  final Project project;
  final Library library;
  final bool dev;
  final WindowsGames? manager;
  @override
  State<WindowsInstall> createState() => _WindowsInstallState();
}

class _WindowsInstallState extends State<WindowsInstall> {
  late WindowsGames games = widget.manager ?? WindowsGames(widget.library);
  String? installed, error;
  bool working = true;
  @override
  void initState() {
    super.initState();
    restore();
  }

  int serial = 0;
  WindowsSnapshot get snapshot =>
      WindowsSnapshot.forProject(widget.library, widget.project.id);
  void restore() {
    final cached = snapshot;
    last = cached;
    installed = cached.version;
    working = installed == null;
    error = null;
    if (!cached.fresh) {
      inspect(force: false);
    } else {
      working = false;
    }
  }

  @override
  void didUpdateWidget(WindowsInstall old) {
    super.didUpdateWidget(old);
    if (old.library != widget.library || old.manager != widget.manager) {
      if (old.manager == null) games.dispose();
      games = widget.manager ?? WindowsGames(widget.library);
      last = null;
    }
    if (old.dev != widget.dev ||
        old.library != widget.library ||
        old.project.id != widget.project.id ||
        !identical(last, snapshot)) {
      serial++;
      restore();
    }
  }

  WindowsSnapshot? last;
  Future<void> inspect({bool force = true}) async {
    if (force) WindowsSnapshot.invalidate(widget.library, widget.project.id);
    final pending = snapshot;
    last = pending;
    final request = ++serial;
    try {
      final item = WindowsGames.localItem(widget.project)!;
      final next = await pending.inspect(() => games.installed(item));
      if (!mounted || request != serial) return;
      if (!identical(pending, snapshot)) {
        restore();
        setState(() {});
        return;
      }
      installed = next;
      error = null;
    } on WindowsCatalogBehind {
      if (!mounted || request != serial) return;
      installed = null;
      error =
          'A newer Windows folder needs a newer catalog. Refresh the catalog or update Core, then check again. Your files have been kept.';
    } catch (_) {
      if (!mounted || request != serial) return;
      installed = null;
      error =
          'Could not verify the installation. Reconnect any previous and current drives, close the app and retry.';
    }
    if (mounted) setState(() => working = false);
  }

  Future<void> uninstall() async {
    final version = installed;
    final item = WindowsGames.localItem(widget.project)!;
    if (version == null || working || games.busy) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialog) => CoreActionDialog(
        title: Text('Uninstall ${widget.project.name}?'),
        content: Text(
          'Remove $version and any verified Core rollback copy. Your saves and settings outside the installation folder will stay. Core stops if it finds unrecognized files.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Uninstall'),
          ),
        ],
      ),
    );
    if (ok != true ||
        !mounted ||
        working ||
        games.busy ||
        version != installed) {
      return;
    }
    setState(() => working = true);
    String? failure;
    try {
      await games.uninstallManaged(item, version);
    } on WindowsMoveFailure catch (e) {
      failure = e.message;
    } catch (_) {
      failure =
          'Removal could not be verified. Check the drive, close the app and try again.';
    }
    if (!mounted) return;
    await inspect();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            failure ??
                (installed == null && error == null
                    ? 'Uninstalled.'
                    : 'Check the installation folder.'),
          ),
        ),
      );
    }
  }

  Future<void> folder({required bool move}) async {
    final version = installed;
    if (working || games.busy || version == null) return;
    setState(() => working = true);
    try {
      if (move) {
        await showInstallationFolders(
          context,
          widget.library,
          manager: games,
          single: (widget.project, version),
        );
      } else {
        await games.openFolder(WindowsGames.localItem(widget.project)!);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              e is WindowsMoveFailure
                  ? e.message
                  : 'Could not open the installation folder. Check the drive and try again.',
            ),
          ),
        );
      }
    }
    if (mounted) await inspect();
  }

  Future<void> act(bool launch, {LinuxBuild? approved}) async {
    if (working) return;
    final queue = !launch && installed != null ? widget.library.updates : null;
    if (!launch &&
        installed != null &&
        approved != null &&
        queue?.source is WindowsUpdates) {
      if (queue!.busy) {
        setState(() => error = 'Finish the current updates first.');
        return;
      }
      final source = queue.source as WindowsUpdates;
      await queue.submit(
        source.forDetails(
          widget.project,
          WindowsGames.localItem(widget.project)!,
          installed!,
          approved,
        ),
      );
      if (mounted) await inspect();
      return;
    }
    setState(() {
      working = true;
      error = null;
    });
    try {
      if (launch) {
        await games.launchLocal(widget.project, installed!);
      } else {
        await games.installLocal(widget.project, approved: approved!);
        await inspect();
        return;
      }
    } catch (_) {
      error =
          'Could not complete this action. Check the version and installation before retrying.';
    }
    if (mounted) setState(() => working = false);
  }

  @override
  void dispose() {
    if (widget.manager == null) {
      games.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: games,
    builder: (context, _) {
      final offer = games.localOffer(widget.project, widget.dev);
      final upgrade =
          offer != null &&
          (installed == null ||
              games.isUpgrade(
                WindowsGames.localItem(widget.project)!,
                installed!,
                offer,
              ));
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (installed != null) ...[
            Text('Installed $installed · Windows x64'),
            FilledButton.icon(
              onPressed: working ? null : () => act(true),
              icon: const Icon(Icons.play_arrow),
              label: Text(
                {
                      'tipstroke',
                      'unai',
                      'typesync',
                      'majika',
                      'trans',
                    }.contains(widget.project.id)
                    ? 'Open'
                    : 'Launch',
              ),
            ),
          ],
          if (offer == null)
            if (games.localOffer(widget.project, !widget.dev) case final other?)
              Text(
                'Select ${other.dev ? 'Development' : 'Stable'} for Windows x64 · ${other.version}.',
              )
            else
              const Text('No verified Windows build in this channel.'),
          if (upgrade &&
              offer.publicDownload == null &&
              !widget.library.github.connected)
            const Text(
              'Connect GitHub with read access to install this private game.',
            )
          else if (upgrade) ...[
            Text('Windows x64 · ${offer.version} · Unsigned preview'),
            FilledButton.icon(
              onPressed: working || error != null
                  ? null
                  : () => act(false, approved: offer),
              icon: const Icon(Icons.download),
              label: Text(
                installed == null
                    ? 'Install for Windows'
                    : 'Update for Windows',
              ),
            ),
          ],
          if (widget.project.id == 'shadow-strike-arena' &&
              widget.dev &&
              offer?.version == '0.6.10')
            const Text(
              'Standard is the default. To test Cheetah, both players need '
              '0.6.10. Choose Settings → LAN → Cheetah (Experimental), Blade '
              '5/5/5 and Sunfall Shrine. Connect by direct IP on UDP 32744.',
            ),
          if (installed != null)
            Wrap(
              spacing: 8,
              children: [
                TextButton.icon(
                  onPressed: working || games.busy
                      ? null
                      : () => folder(move: false),
                  icon: const Icon(Icons.folder_open_rounded),
                  label: const Text('Open installation folder'),
                ),
                TextButton.icon(
                  onPressed: working || games.busy
                      ? null
                      : () => folder(move: true),
                  icon: const Icon(Icons.drive_file_move_outline),
                  label: const Text('Move installation'),
                ),
                if (games.supportsManagedRemoval)
                  TextButton.icon(
                    onPressed: working || games.busy ? null : uninstall,
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('Uninstall'),
                  ),
              ],
            ),
          if (games.supportsManagedRemoval && installed != null)
            CheckboxListTile(
              value: games.keepPrevious(
                WindowsGames.localItem(widget.project)!,
              ),
              title: const Text('Keep one previous version after updates'),
              onChanged: working || games.busy
                  ? null
                  : (v) async {
                      await games.setKeepPrevious(
                        WindowsGames.localItem(widget.project)!,
                        v == true,
                      );
                      if (mounted) setState(() {});
                    },
            ),
          if (games.cleanupDeferred)
            const Text(
              'Older files kept. Use Open installation folder to inspect them. Core only removes copies with matching ownership records.',
            ),
          if (games.status.isNotEmpty) Text(games.status),
          if (games.busy)
            TextButton(onPressed: games.cancel, child: const Text('Cancel')),
          if (error != null) ...[
            Text(error!),
            TextButton(
              onPressed: working
                  ? null
                  : () {
                      setState(() => working = true);
                      inspect();
                    },
              child: const Text('Check again'),
            ),
          ],
        ],
      );
    },
  );
}

// Ask the same resolver as the Install button, across both channels.
bool windowsBuildAvailable(Library? library, Project p) {
  if (!managedWindows(p)) return false;
  final games = library == null ? null : WindowsGames(library);
  try {
    for (final dev in [false, true]) {
      final build = games == null
          ? WindowsGames.offer(p, dev)
          : games.localOffer(p, dev);
      if (build != null &&
          (build.publicDownload != null || library?.github.connected == true)) {
        return true;
      }
    }
    return false;
  } finally {
    games?.dispose();
  }
}

Future<Set<String>> offlineWindowsTitles(Library library) async {
  final found = <String>{};
  if (!Platform.isWindows || !library.device.windowsX64) return found;
  final base = Platform.environment['LOCALAPPDATA'];
  if (base == null || !Directory('$base/CoreManagedGames').existsSync()) {
    return found;
  }
  final games = WindowsGames(library);
  try {
    for (final p in library.projects) {
      final item = WindowsGames.localItem(p);
      if (item == null || windowsBuildAvailable(library, p)) continue;
      try {
        if (await games.installed(item) != null) found.add(p.id);
      } catch (_) {
        // No offline launch route until the installed files can be verified.
      }
    }
  } finally {
    games.dispose();
  }
  return found;
}
