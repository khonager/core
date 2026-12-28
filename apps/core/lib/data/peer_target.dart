import 'dart:async';
import 'dart:io';
import '../domain/project.dart';
import '../platform/direct_peer.dart';
import '../platform/linux_store.dart';
import 'github.dart';
import 'linux_download.dart';
import 'linux_updates.dart';
import 'paired_catalog.dart';

class PeerTarget {
  PeerTarget(this.project, this.store, this.cache, this.github);
  final Project project;
  final LinuxStore store;
  final Directory cache;
  final GitHub github;
  LinuxDownload? _download;
  bool _cancelled = false;
  // Keep local diagnostics off the wire.
  String? updateProblem;

  void stop() {
    _cancelled = true;
    _download?.cancel();
  }

  Future<Map> run(
    DirectPeer wire,
    InternetAddress address,
    String controller,
    Set<String> capabilities,
    void Function(int) ready,
    Future<bool> Function(String, LinuxBuild) approve,
    void Function(String) status, {
    required Future<bool> Function() stillPaired,
  }) async {
    if (!LinuxStore.supported ||
        !project.developmentFeed ||
        project.id != 'elemental' ||
        github.connected) {
      throw StateError('Unsupported target');
    }
    final grants = Set.of(capabilities);
    Map<String, dynamic>? old;
    LinuxBuild? offer;
    Future<LinuxBuild?> latest(Project p) async => LinuxBuild.latest(
      p,
      await github.releases(p, revalidate: true),
      true,
      Directory('${cache.path}/offline'),
    );
    bool active() => !_cancelled && !wire.stopped;
    final catalog = PairedCatalog(
      project: project,
      installed: (id) async => old = await store.installed(id),
      resolve: (p) async => offer = await latest(p),
      granted: (op) =>
          active() &&
          {'inventory', 'install', 'update'}.contains(op) &&
          grants.contains(op),
    );
    return wire.serve(
      address: address,
      controller: controller,
      catalog: catalog,
      ready: ready,
      stillPaired: stillPaired,
      confirm: () async {
        const denied = {'state': 'rejected'};
        final chosen = offer!;
        final base = old;
        if (!await stillPaired() || !active()) return denied;
        if (base != null && chosen.preview?.deltaDigest == null) {
          updateProblem =
              'No verified patch. Open EOS in the Deck library to review download options.';
          return denied;
        }
        final watch = Stopwatch()..start();
        if (!await approve(
              base?['version'] ?? 'Not installed',
              chosen,
            ).timeout(const Duration(seconds: 60), onTimeout: () => false) ||
            !active()) {
          return denied;
        }
        status('Checking the approved release…');
        final check = await latest(project);
        if (!active() ||
            check == null ||
            check.local != null ||
            check.version != chosen.version ||
            check.digest != chosen.digest ||
            check.size != chosen.size ||
            check.assetId != chosen.assetId ||
            check.sha != chosen.sha ||
            check.publicDownload != chosen.publicDownload ||
            check.preview?.deltaDigest != chosen.preview?.deltaDigest ||
            !await stillPaired() ||
            !active() ||
            watch.elapsed >= const Duration(minutes: 4)) {
          return denied;
        }
        final expiry = Timer(const Duration(minutes: 4) - watch.elapsed, stop);
        try {
          status(base == null ? 'Verifying download…' : 'Verifying EOS patch…');
          final download = _download = LinuxDownload(github, cache);
          // A remote update can only use a direct patch pinned by the
          // approved tag. Other routes need a separate local review.
          final update = base == null
              ? null
              : await linuxUpdate(project, check, base, download);
          if (base != null && update == null) {
            updateProblem =
                'No matching patch. Open EOS in the Deck library to review download options.';
            return denied;
          }
          final file = base == null
              ? await download.fetch(project, check, (_) {})
              : update!.patch;
          if (!active() || !await stillPaired() || !active()) return denied;
          status('Installing verified files…');
          final spec = project.linuxX64!;
          await store.install(
            id: project.id,
            name: project.name,
            executable: project.linuxPath(spec['executable'], check.version),
            requiredFiles: (spec['files'] as List)
                .cast<String>()
                .map((v) => project.linuxPath(v, check.version))
                .toList(),
            archive: file,
            delta: update?.delta,
            digest: check.digest,
            size: check.size,
            version: check.version,
            dev: true,
            sha: check.sha,
            requireEmpty: base == null,
            expectedDevelopment: base == null
                ? null
                : (
                    version: base['version'] as String,
                    digest: base['digest'] as String,
                  ),
            cancelled: () => !active(),
          );
          final after = await store.installed(project.id);
          if (after?['version'] != check.version ||
              after?['digest'] != check.digest ||
              after?['sha'] != check.sha ||
              after?['dev'] != true) {
            throw StateError('Verify installation locally');
          }
          try {
            await file.delete();
          } on FileSystemException {
            /* Resumable public cache. */
          }
          status('Installed EOS ${check.version}');
          return {
            'state': 'installed',
            'project': 'elemental',
            'channel': 'Development',
            'version': check.version,
          };
        } catch (_) {
          if (base == null) rethrow;
          updateProblem =
              'Could not confirm the patch. No full download started. Check EOS in the Deck library.';
          return denied;
        } finally {
          expiry.cancel();
        }
      },
    );
  }
}
