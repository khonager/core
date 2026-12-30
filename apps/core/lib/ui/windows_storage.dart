import 'package:material_ui/material_ui.dart';

import 'paired_actions.dart';
import '../data/library.dart';
import '../data/windows_games.dart';
import '../domain/project.dart';
import '../platform/catalog_link.dart' show Item;

Future<void> showInstallationFolders(
  BuildContext context,
  Library library, {
  WindowsGames? manager,
  (Project, String)? single,
}) async {
  final games = manager ?? WindowsGames(library);
  try {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _Folders(games, single),
    );
  } finally {
    if (manager == null) games.dispose();
  }
}

enum _Step { choose, confirmDefault, checking, review, moving, results }

typedef _Move = ({Item item, String name, String version, String source});

class _Folders extends StatefulWidget {
  const _Folders(this.games, this.single);
  final WindowsGames games;
  final (Project, String)? single;
  @override
  State<_Folders> createState() => _FoldersState();
}

class _FoldersState extends State<_Folders> {
  WindowsGames get games => widget.games;
  final moves = <_Move>[];
  final skipped = <String>[];
  final results = <Item, String>{};
  _Step step = _Step.choose;
  String? folder, notice;
  int current = 0;
  bool picking = false, cancelled = false;
  bool get busy => picking || step == _Step.moving || step == _Step.checking;
  bool get single => widget.single != null;
  String managed(String parent) =>
      '${parent.replaceFirst(RegExp(r'[\\/]+$'), '')}\\CoreManagedGames';

  String get defaultPath {
    try {
      return managed(games.defaultLocation);
    } catch (_) {
      return 'Default folder unavailable. Check the drive or choose another folder.';
    }
  }

  Future<void> choose({bool changeDefault = false, bool reset = false}) async {
    if (busy || games.busy) return;
    setState(() {
      picking = true;
      notice = null;
    });
    try {
      folder = reset ? null : await games.pickLocation();
      if (!mounted || (!reset && folder == null)) return;
      if (changeDefault) {
        setState(() => step = _Step.confirmDefault);
        return;
      }
      setState(() => step = _Step.checking);
      moves.clear();
      skipped.clear();
      final target = widget.single;
      final projects = target != null
          ? [target.$1]
          : games.library.projects.toList();
      final seen = <Item>{};
      for (final project in projects) {
        if (cancelled || !mounted) break;
        final item = WindowsGames.localItem(project);
        if (item == null || !seen.add(item)) continue;
        try {
          final version = await games.installed(item);
          if (target != null && version != target.$2) {
            skipped.add(
              '${project.name} changed. Reopen the app details and try again.',
            );
            continue;
          }
          if (version == null) continue;
          moves.add((
            item: item,
            name: project.name,
            version: version,
            source: games.location(item, version),
          ));
        } catch (_) {
          skipped.add(
            '${project.name} could not be verified and will stay in place.',
          );
        }
      }
      if (!mounted) return;
      if (cancelled) {
        Navigator.pop(context);
        return;
      }
      step = _Step.review;
    } catch (e) {
      step = _Step.choose;
      notice = e is WindowsMoveFailure
          ? e.message
          : 'Could not check this folder. Check the drive and try again.';
    } finally {
      if (mounted) setState(() => picking = false);
    }
  }

  Future<void> saveDefault() async {
    if (busy || step != _Step.confirmDefault) return;
    setState(() => picking = true);
    try {
      await games.setDefaultLocation(folder);
      notice = 'Default folder saved.';
    } catch (e) {
      notice = e is WindowsMoveFailure
          ? e.message
          : 'Could not save the default folder.';
    } finally {
      if (mounted) {
        setState(() {
          step = _Step.choose;
          picking = false;
        });
      }
    }
  }

  void stop() {
    setState(() => cancelled = true);
    if (step == _Step.moving) games.cancel();
  }

  Future<void> move() async {
    if (busy || step != _Step.review || moves.isEmpty) return;
    setState(() => step = _Step.moving);
    for (final entry in moves) {
      if (!mounted) return;
      if (cancelled) {
        results[entry.item] = 'Skipped after cancellation.';
        continue;
      }
      setState(() => current++);
      try {
        if (games.location(entry.item, entry.version) != entry.source) {
          results[entry.item] = 'Skipped because the location changed.';
          continue;
        }
        results[entry.item] = await games.moveInstallation(
          entry.item,
          folder!,
          entry.version,
        );
      } catch (e) {
        results[entry.item] = e is WindowsMoveFailure
            ? e.message
            : 'Move failed. Check the drive and try again.';
      }
    }
    if (mounted) setState(() => step = _Step.results);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final choosing = step == _Step.choose;
    final moving = step == _Step.moving;
    final reviewing = step == _Step.review;
    final saving = step == _Step.confirmDefault;
    final finished = step == _Step.results;
    final checking = step == _Step.checking;
    return PopScope(
      canPop: !busy,
      child: CoreActionDialog(
        title: Text(
          finished
              ? 'Move results'
              : saving
              ? 'Change the default folder?'
              : single
              ? 'Move ${widget.single!.$1.name}'
              : choosing
              ? 'Installation folders'
              : 'Move all installations',
        ),
        scrollable: true,
        content: SizedBox(
          width: 490,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (choosing && !single) ...[
                Text('New installations', style: text.titleMedium),
                const SizedBox(height: 6),
                SelectableText(defaultPath),
                const SizedBox(height: 6),
                const Text(
                  'Choose a parent folder. Core creates CoreManagedGames inside it. Existing installations keep their locations.',
                ),
                Wrap(
                  spacing: 8,
                  children: [
                    TextButton.icon(
                      icon: const Icon(Icons.folder_open_rounded),
                      label: const Text('Change default'),
                      onPressed: busy
                          ? null
                          : () => choose(changeDefault: true),
                    ),
                    TextButton(
                      onPressed: busy
                          ? null
                          : () => choose(changeDefault: true, reset: true),
                      child: const Text('Restore default'),
                    ),
                  ],
                ),
                const Divider(height: 28),
                Text('Existing installations', style: text.titleMedium),
                const SizedBox(height: 6),
                const Text(
                  'Choose a parent folder to move verified apps and games together. You can review the list first.',
                ),
              ],
              if (choosing && single)
                const Text(
                  'Choose a parent folder. Core will use the CoreManagedGames folder inside it for this installation and its updates.',
                ),
              if (saving) ...[
                const Text(
                  'New installations will go here. Existing installations will stay where they are.',
                ),
                const SizedBox(height: 8),
                SelectableText(
                  folder == null
                      ? r'%LOCALAPPDATA%\CoreManagedGames'
                      : managed(folder!),
                ),
              ],
              if (checking) ...[
                const Text('Checking installed apps and games…'),
                const SizedBox(height: 12),
                const LinearProgressIndicator(),
              ],
              if (reviewing && moves.isEmpty)
                const Text('No verified installations to move.'),
              if ((reviewing && moves.isNotEmpty) || moving || finished) ...[
                Text('Destination', style: text.labelLarge),
                SelectableText(managed(folder!)),
                const SizedBox(height: 12),
              ],
              if (reviewing && moves.isNotEmpty)
                const Text(
                  'Close the apps and games first. Core verifies each copy before removing the old installation. Saves and documents stay in place.',
                ),
              if (moving)
                AnimatedBuilder(
                  animation: games,
                  builder: (context, _) => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '$current of ${moves.length} · ${moves[current - 1].name}',
                        style: text.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      LinearProgressIndicator(value: games.progress),
                      const SizedBox(height: 8),
                      Text(cancelled ? 'Stopping…' : games.status),
                    ],
                  ),
                ),
              if (finished || reviewing)
                for (final entry in moves) ...[
                  const SizedBox(height: 12),
                  Text(
                    '${entry.name} · ${entry.version}',
                    style: text.labelLarge,
                  ),
                  if (finished)
                    Text(results[entry.item]!)
                  else
                    SelectableText(entry.source),
                ],
              if (finished || reviewing)
                for (final warning in skipped)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(warning),
                  ),
              if (notice != null && choosing)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(notice!),
                ),
            ],
          ),
        ),
        actions: [
          if (checking || moving)
            TextButton(
              onPressed: cancelled ? null : stop,
              child: const Text('Cancel'),
            )
          else ...[
            TextButton(
              autofocus: true,
              onPressed: busy ? null : () => Navigator.pop(context),
              child: Text(
                (choosing && !single) ||
                        finished ||
                        (reviewing && moves.isEmpty)
                    ? 'Close'
                    : 'Cancel',
              ),
            ),
            if (choosing)
              FilledButton(
                onPressed: busy ? null : () => choose(),
                child: Text(single ? 'Choose folder' : 'Move all'),
              ),
            if (saving)
              FilledButton(
                onPressed: busy ? null : saveDefault,
                child: const Text('Save default'),
              ),
            if (reviewing && moves.isNotEmpty)
              FilledButton(
                onPressed: busy ? null : move,
                child: Text(single ? 'Move' : 'Move all (${moves.length})'),
              ),
          ],
        ],
      ),
    );
  }
}
