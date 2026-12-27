import 'dart:convert';

import 'dart:math';

import '../domain/project.dart';

import 'linux_download.dart';

/// Deliberately has no installation, download, launch or persistence API.
/// Bind one instance to one mutually authenticated connection.
class PairedCatalog {
  PairedCatalog({
    required this.project,
    required this.installed,
    required this.resolve,
    required this.granted,
    this.lifetime = const Duration(seconds: 30),
  });
  final Project project;
  final Future<Map<String, dynamic>?> Function(String) installed;
  final Future<LinuxBuild?> Function(Project) resolve;
  // Evaluate the current grant before and after any asynchronous reads.
  final bool Function(String) granted;
  final Duration lifetime;
  final _clock = Stopwatch();
  void begin() => _clock.start();
  final nonce = challenge();
  bool _used = false;
  bool _stopped = false;
  void stop() => _stopped = true;
  static String challenge() {
    final rng = Random.secure();
    return base64Url.encode(List.generate(32, (_) => rng.nextInt(256)));
  }

  bool _allowed(String op) =>
      !_stopped && _clock.elapsed < lifetime && granted(op);

  Future<Map<String, Object>> handle(Object? input) async {
    const denied = {'state': 'rejected'};
    if (_used) return denied;
    _used = true;
    begin();
    try {
      if (project.id != 'elemental' ||
          project.repository != 'khonager/core' ||
          !project.developmentFeed ||
          input is! Map<String, dynamic> ||
          input['nonce'] != nonce) {
        return denied;
      }
      final op = input['op'];
      if (op is! String ||
          !const {'inventory', 'install', 'update'}.contains(op) ||
          !_allowed(op)) {
        return denied;
      }
      final read = op == 'inventory';
      if (read
          ? input.length != 2
          : input.length != 5 ||
                input['project'] != project.id ||
                input['channel'] != 'Development' ||
                input['version'] is! String ||
                !RegExp(
                  r'^\d{1,6}\.\d{1,6}\.\d{1,6}$',
                ).hasMatch(input['version'])) {
        return denied;
      }
      final current = await installed(project.id);
      if (!_allowed(op)) return denied;
      final version = current?['version'];
      if (current != null &&
          (version is! String ||
              !RegExp(r'^\d{1,6}\.\d{1,6}\.\d{1,6}$').hasMatch(version) ||
              current['dev'] != true)) {
        return denied;
      }
      if (read) {
        return {
          'state': 'online',
          'installed': [
            if (current != null)
              {
                'project': project.id,
                'version': version,
                'channel': 'Development',
              },
          ],
        };
      }
      if ((op == 'install') != (current == null)) return denied;
      final offer = await resolve(project);
      if (!_allowed(op) ||
          offer == null ||
          offer.local != null ||
          !offer.dev ||
          offer.publicDownload == null ||
          offer.sha == null ||
          offer.assetId == null ||
          offer.size <= 0 ||
          !RegExp(r'^sha256:[a-f0-9]{64}$').hasMatch(offer.digest) ||
          offer.version != input['version'] ||
          (current != null &&
              (compareAvailableVersion(version, offer.version) ?? 0) <= 0)) {
        return denied;
      }
      return {
        'state': 'eligible-for-local-review',
        'op': op,
        'project': project.id,
        'version': offer.version,
        'channel': 'Development',
      };
    } catch (_) {
      return denied;
    }
  }
}
