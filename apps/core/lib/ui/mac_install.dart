import 'package:material_ui/material_ui.dart';

import '../data/library.dart';
import '../domain/project.dart';

// The shared catalog also describes mobile editions and older desktop ports.
// Use the same text in search results and details for this Mac.
String macDescription(Project project) => switch (project.id) {
  'elemental' => 'Cross the river together using elemental powers.',
  'tipstroke' => 'A local-first drawing app.',
  'gram-witness' => 'A standalone preview that installs separately from Gram.',
  'pocket-parade' =>
    'A local party game for two to six players on one computer.',
  _ => project.description,
};

enum _Location { applications, internal }

class MacAccess extends StatelessWidget {
  const MacAccess(this.library, {super.key});
  final Library library;

  Future<void> _change(BuildContext context) async {
    final manager = library.mac!;
    final current = manager.folderLabel;
    final choice = await showDialog<_Location>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('Change library folder?'),
        content: Text(
          'Your apps and files stay in $current. Core will show installed '
          'apps from the new location. Switch back to see this library again.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          if (current != 'Core storage')
            TextButton(
              onPressed: () => Navigator.pop(context, _Location.internal),
              child: const Text('Use Core storage'),
            ),
          FilledButton(
            onPressed: () => Navigator.pop(context, _Location.applications),
            child: const Text('Choose Applications folder'),
          ),
        ],
      ),
    );
    if (!context.mounted ||
        choice == null ||
        !manager.canChangeFolder ||
        manager.folderLabel != current) {
      return;
    }
    if (choice == _Location.internal) {
      await manager.useCoreStorage();
    } else {
      await manager.changeFolder();
    }
  }

  @override
  Widget build(BuildContext context) {
    final manager = library.mac;
    if (manager == null) return const SizedBox.shrink();
    final style = Theme.of(context).textTheme.bodySmall;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 6,
        children: [
          if (manager.authorized) ...[
            Row(
              spacing: 8,
              children: [
                const Icon(Icons.folder_open_rounded, size: 18),
                Expanded(child: Text(manager.folderLabel, style: style)),
                TextButton(
                  onPressed: manager.canChangeFolder
                      ? () => _change(context)
                      : null,
                  child: const Text('Change folder'),
                ),
              ],
            ),
            if (manager.sessionOnly)
              Text(
                'Access lasts until you quit Core. Choose this folder again next time.',
                style: style,
              ),
          ] else ...[
            Text(
              'Install in ~/Applications or /Applications, or use private Core storage without granting folder access.',
              style: style,
            ),
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton(
                  onPressed: manager.canChangeFolder ? manager.authorize : null,
                  child: const Text('Choose Applications folder'),
                ),
                TextButton(
                  onPressed: manager.canChangeFolder
                      ? manager.useCoreStorage
                      : null,
                  child: const Text('Use Core storage'),
                ),
              ],
            ),
          ],
          if (manager.error('access') case final error?) _MacError(error),
        ],
      ),
    );
  }
}

class _MacError extends StatelessWidget {
  const _MacError(this.message);
  final String message;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Text(
      message,
      style: TextStyle(color: Theme.of(context).colorScheme.error),
    ),
  );
}

class MacInstall extends StatelessWidget {
  const MacInstall({
    super.key,
    required this.library,
    required this.project,
    required this.dev,
  });

  final Library library;
  final Project project;
  final bool dev;

  @override
  Widget build(BuildContext context) {
    final manager = library.mac;
    if (!library.device.macSupported) {
      return const Text('Mac installs require Apple silicon or Intel x86-64.');
    }
    if (manager == null) {
      return const Text(
        'The macOS catalog is unavailable. Reopen Core to check again.',
      );
    }
    final id = project.id;
    final self = id == 'core';
    final installed = manager.installed(id);
    final release = manager.release(id, dev);
    final other = release == null ? manager.release(id, !dev) : null;
    final busy = manager.busy(id);
    final progress = manager.progress(id);
    final game = project.category == 'Games';
    final restart = self && manager.restartRequired;
    final internal = manager.folderLabel == 'Core storage';
    final applications = manager.folderLabel == '/Applications/Core Library'
        ? '/Applications'
        : '~/Applications';
    final accessError = manager.error('access');
    final installError = manager.error(id);
    final style = Theme.of(context).textTheme.bodySmall;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        if (installed != null) ...[
          Text(
            'Installed ${installed.version} (build ${installed.build}) · macOS',
          ),
          if (!self)
            FilledButton.icon(
              onPressed: busy ? null : () => manager.launch(id),
              icon: Icon(
                game ? Icons.play_arrow_rounded : Icons.open_in_new_rounded,
              ),
              label: Text(game ? 'Play' : 'Open'),
            ),
        ],
        if (restart)
          Text(
            'Quit Core and reopen $applications/Core.app to finish updating.',
          )
        else if (busy) ...[
          LinearProgressIndicator(
            semanticsLabel: 'Installing ${project.name}',
            value: progress,
          ),
          Row(
            children: [
              Expanded(
                child: Text(
                  progress == null || progress >= 1
                      ? 'Verifying and installing…'
                      : 'Downloading · ${(progress * 100).floor()}%',
                ),
              ),
              if (progress != null)
                TextButton(
                  onPressed: () => manager.cancel(id),
                  child: const Text('Cancel'),
                ),
            ],
          ),
        ] else if (release == null) ...[
          if (other != null)
            Text(
              'Select ${dev ? 'Stable' : 'Development'} for macOS · ${other.version}.',
            )
          else if (project.safeWebsite == null || installed != null)
            const Text('No verified macOS build in this channel.'),
        ] else if (self && !manager.authorized)
          const Text(
            'To update Core, choose the folder containing Core.app in the library (~/Applications or /Applications).',
          )
        else if (self && internal)
          const Text(
            'Core storage supports app and game updates. To update Core itself, choose Change folder and select the folder containing Core.app (~/Applications or /Applications).',
          )
        else if (self && installed == null)
          Text(
            'To update Core here, move Core.app to $applications and reopen it, or select its Applications folder using Change folder.',
          )
        else if (installed == null || release.build > installed.build) ...[
          Text(
            'macOS · ${release.version} (build ${release.build}) · ${(release.size / 1000000).toStringAsFixed(1)} MB',
          ),
          Text(
            'Ad hoc signed preview. Apple has not notarized this build. Gatekeeper may block it.',
            style: style,
          ),
          FilledButton.icon(
            onPressed: () => manager.install(release),
            icon: const Icon(Icons.download_rounded),
            label: Text(
              self
                  ? 'Update Core'
                  : installed == null
                  ? 'Install for macOS'
                  : 'Update for macOS',
            ),
          ),
        ] else if (installed.build > release.build)
          const Text(
            'A newer build is installed. Core keeps your current version.',
          )
        else
          const Text('Up to date in this channel.'),
        if (manager.stale(id))
          Text(
            'Couldn’t refresh macOS releases. Showing the saved catalog.',
            style: style,
          ),
        if (accessError != null && release != null) _MacError(accessError),
        if (installError != null && installError != accessError)
          _MacError(installError),
      ],
    );
  }
}
