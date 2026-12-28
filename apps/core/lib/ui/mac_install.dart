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

class MacAccess extends StatelessWidget {
  const MacAccess(this.library, {super.key});
  final Library library;

  @override
  Widget build(BuildContext context) {
    final manager = library.mac;
    if (manager == null || manager.authorized) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          const Text(
            'Choose your home Applications folder so Core can install apps and check existing copies.',
          ),
          OutlinedButton.icon(
            onPressed: manager.authorize,
            label: const Text('Choose Applications folder'),
            icon: const Icon(Icons.folder_open_rounded),
          ),
          if (manager.error('access') case final error?)
            Semantics(
              liveRegion: true,
              child: Text(
                error,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
    );
  }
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
          const Text(
            'Quit Core and reopen ~/Applications/Core.app to finish updating.',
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
            'Choose your Applications folder in the library to check for Core updates.',
          )
        else if (self && installed == null)
          const Text(
            'To update Core here, move Core.app to ~/Applications and reopen it.',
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
        if (manager.error(id) case final error?)
          Semantics(
            liveRegion: true,
            child: Text(
              error,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
      ],
    );
  }
}
