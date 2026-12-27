import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import '../domain/project.dart';
import '../platform/desktop_arch_stub.dart'
    if (dart.library.io) '../platform/desktop_arch.dart'
    as arch;

bool hasNixInstall(Project p) => LinuxInstall.supports(p);

class LinuxInstall extends StatefulWidget {
  const LinuxInstall(this.project, {super.key});

  static final _available =
      arch.linuxX64 &&
      (_LinuxInstallState._manager?.isNotEmpty ?? false) &&
      File(_LinuxInstallState._manager!).existsSync();

  // Match scripts/linux/manager.py APPS. An Android ID is not a Nix package.
  static bool supports(Project p) =>
      _available &&
      p.packageId != null &&
      const {
        'core',
        'trans',
        'typesync',
        'trace',
        'majika',
        'dreamcord',
        'gram',
        'riverfold',
        'tipstroke',
        'adwise',
        'roid',
        'unai',
      }.contains(p.id);
  final Project project;

  @override
  State<LinuxInstall> createState() => _LinuxInstallState();
}

class _LinuxInstallState extends State<LinuxInstall> {
  static final _manager = kIsWeb || !Platform.isLinux
      ? null
      : Platform.environment['CORE_LINUX_MANAGER'];
  // The process outlives a details screen. Reattach when the project reopens.
  static final _jobs = <String, Future<ProcessResult>>{};
  static final _messages = <String, String>{};
  String? revision;
  String? nixPackage;
  String? message;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    if (LinuxInstall.supports(widget.project)) {
      final id = widget.project.id;
      message = _messages[id];
      if (_jobs.containsKey(id)) run('install');
      final file = File(
        '${Platform.environment['CORE_LINUX_HOME']}/${widget.project.id}/current/revision',
      );
      if (file.existsSync()) {
        revision = file.readAsStringSync().trim();
      } else {
        final packages =
            jsonDecode(Platform.environment['CORE_NIX_PACKAGES'] ?? '{}')
                as Map<String, dynamic>;
        nixPackage = packages[widget.project.id] as String?;
      }
    }
  }

  Future<void> run(String action) async {
    final p = widget.project;
    setState(() {
      busy = true;
      message = null;
    });
    try {
      final args = [_manager!, action, p.id];
      if (action == 'open') {
        await Process.start('python3', args, mode: ProcessStartMode.detached);
        return;
      }
      final progress = linuxProgress(p.id);
      if (!_jobs.containsKey(p.id)) {
        progress.value = revision == null ? 'Installing…' : 'Updating…';
      }
      final result = await _jobs.putIfAbsent(
        p.id,
        () => Process.run('python3', args).whenComplete(() {
          _jobs.remove(p.id);
        }),
      );
      progress.value = result.exitCode == 0
          ? 'Installed'
          : 'Install failed · View details';
      if (result.exitCode != 0) {
        final error = result.stderr.toString().trim();
        message = error.length > 700
            ? error.substring(error.length - 700)
            : error;
      } else {
        final next = result.stdout.toString().trim();
        message = next == revision
            ? 'Already up to date.'
            : p.id == 'core'
            ? 'Close and reopen Core to use the update.'
            : 'Ready to open.';
        revision = next;
        nixPackage = null;
      }
    } on ProcessException catch (error) {
      if (action == 'install') {
        linuxProgress(p.id).value = 'Install failed · View details';
      }
      message = error.message;
    } finally {
      if (action == 'install' && message != null) _messages[p.id] = message!;
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.project;
    if (!LinuxInstall.supports(p)) return const SizedBox.shrink();
    final installed = revision != null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('NixOS', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          if (p.id == 'motomeru')
            const Text('Android launcher • No Linux version')
          else if (nixPackage != null) ...[
            Text('Installed via Nix · $nixPackage'),
            const SizedBox(height: 10),
            if (busy)
              const LinearProgressIndicator()
            else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: () => run('open'),
                    icon: const Icon(Icons.open_in_new_rounded),
                    label: const Text('Open'),
                  ),
                  OutlinedButton(
                    onPressed: () => run('install'),
                    child: const Text('Install separate Core copy'),
                  ),
                ],
              ),
            const SizedBox(height: 8),
            const Text(
              'Nix manages this installation. Core can update a separate copy without changing your system package.',
            ),
            if (message != null) SelectableText(message!),
          ] else ...[
            Text(
              [
                if (installed) 'Installed · ${revision!.substring(0, 7)}',
                if (p.id == 'riverfold')
                  'Unstable branch'
                else
                  'GitHub · ${p.repository}',
              ].join('   '),
            ),
            const SizedBox(height: 10),
            if (busy) ...[
              const LinearProgressIndicator(),
              const Text(
                'Checking and building with Nix… This can take several minutes.',
              ),
            ] else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: () => run('install'),
                    icon: Icon(
                      installed
                          ? Icons.refresh_rounded
                          : Icons.download_rounded,
                    ),
                    label: Text(
                      installed ? 'Update ${p.name}' : 'Install for my user',
                    ),
                  ),
                  if (installed && p.id != 'core')
                    OutlinedButton(
                      onPressed: () => run('open'),
                      child: const Text('Open'),
                    ),
                ],
              ),
            if (message != null) SelectableText(message!),
          ],
        ],
      ),
    );
  }
}

// Shared between library rows and details, including while navigating.
final _progress = <String, ValueNotifier<String?>>{};
ValueNotifier<String?> linuxProgress(String id) =>
    _progress.putIfAbsent(id, () => ValueNotifier<String?>(null));
