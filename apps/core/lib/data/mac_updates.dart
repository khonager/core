import '../domain/mac_release.dart';
import '../domain/project.dart';
import 'library.dart';
import 'mac_manager.dart';
import 'update_queue.dart';

/// Uses the library's authorized location, pinned Mac catalogs and installer.
/// Scanning never opens a folder picker or changes the selected channel.
class MacUpdates extends UpdateSource {
  MacUpdates(this.library);
  final Library library;
  bool _closed = false;

  static bool eligible(MacManager mac, MacRelease release, MacInstalled old) =>
      old.build < release.build &&
      (compareAvailableVersion(old.version, release.version) ?? -1) >= 0 &&
      !(release.self &&
          (mac.restartRequired || mac.folderLabel == 'Core storage'));

  static bool hasAvailable(Library library) {
    final mac = library.mac;
    if (!library.device.macSupported || mac == null || !mac.authorized) {
      return false;
    }
    for (final project in library.projects) {
      final id = project.id;
      final old = mac.installed(id);
      if (old == null || mac.busy(id)) continue;
      final release = mac.release(id, library.prefersDevelopment(project));
      if (release != null &&
          eligible(mac, release, old) &&
          mac.recentlyVerified(id)) {
        return true;
      }
    }
    return false;
  }

  @override
  String? warning;
  @override
  String get advisory =>
      'Apple hasn’t notarized these ad hoc signed previews. Gatekeeper may block them.';

  @override
  Future<List<UpdateItem>> scan({required bool refresh}) async {
    warning = null;
    final mac = library.mac;
    if (_closed || !library.device.macSupported || mac == null) {
      warning = 'Mac updates are unavailable on this device.';
      return [];
    }
    await mac.ready;
    if (!mac.authorized) {
      warning =
          mac.error('access') ??
          'Choose your install folder in Library to check for updates.';
      return [];
    }
    if (refresh) await mac.refresh(force: true);
    await mac.inspect();
    final folder = mac.folderLabel;
    final items = <UpdateItem>[];
    for (final project in library.projects) {
      final id = project.id;
      final dev = library.prefersDevelopment(project);
      final release = mac.release(id, dev);
      final old = mac.installed(id);
      if (release == null || old == null || !eligible(mac, release, old)) {
        continue;
      }
      final reason = mac.busy(id)
          ? 'Already updating in Library.'
          : !await mac.isIdle(release)
          ? 'Quit the app and check again.'
          : null;
      // Some Mac previews advance CFBundleVersion only.
      String label(String version, int build) {
        if (old.version != release.version) return version;
        final suffix = release.self ? 'preview' : 'dev';
        return '$version-$suffix.$build';
      }

      items.add(
        UpdateItem(
          id: id,
          title: project.name,
          icon: project.icon,
          installed: label(old.version, old.build),
          version: label(release.version, release.build),
          development: dev,
          self: release.self,
          bytes: release.size,
          disabledReason: reason,
          binding: [
            folder,
            old.version,
            old.build,
            release.channel,
            release.arch,
            release.version,
            release.build,
            release.assetId,
            release.commit,
            release.digest,
          ].join('|'),
          apply: (run) => _apply(run, mac, project, release, old, dev, folder),
        ),
      );
    }
    if (!mac.authorized || mac.folderLabel != folder) {
      warning = 'The install folder changed. Check for updates again.';
      return [];
    }
    final notices = [
      if (mac.restartRequired) 'Quit and reopen Core to finish updating.',
      if (mac.feed.stale || mac.apps?.stale == true)
        'Couldn’t refresh Mac releases. Showing saved versions.',
    ];
    warning = notices.isEmpty ? null : notices.join(' ');
    return items;
  }

  Future<UpdateResult> _apply(
    UpdateRun run,
    MacManager mac,
    Project project,
    MacRelease release,
    MacInstalled old,
    bool dev,
    String folder,
  ) async {
    final id = release.id;
    bool selected() =>
        !_closed &&
        mac.authorized &&
        mac.folderLabel == folder &&
        library.prefersDevelopment(project) == dev &&
        mac.release(id, dev)?.same(release) == true;
    run.check();
    if (!selected() || mac.busy(id) || (release.self && mac.restartRequired)) {
      throw const UpdateFailure(
        'Selection changed or busy. Check for updates again.',
      );
    }
    if (!await mac.isIdle(release)) {
      throw UpdateFailure('Quit ${project.name} and retry.');
    }
    run.check();
    if (!selected()) {
      throw const UpdateFailure('Selection changed. Check again.');
    }

    void progress() {
      if (!mac.busy(id)) return;
      final value = mac.progress(id);
      if (value == null) {
        run.report('Verifying and installing…');
      } else {
        run.report(
          'Downloading…',
          progress: value,
          cancel: () => mac.cancel(id),
        );
      }
    }

    mac.addListener(progress);
    try {
      await mac.update(release, expected: old, isSelected: selected);
    } finally {
      mac.removeListener(progress);
    }
    final after = mac.installed(id);
    if (mac.folderLabel == folder &&
        after?.build == release.build &&
        after?.version == release.version &&
        (!release.self || mac.restartRequired)) {
      return release.self ? UpdateResult.restart : UpdateResult.installed;
    }
    run.check();
    throw UpdateFailure(
      mac.error('access') ??
          mac.error(id) ??
          'The app or selection changed. Check for updates again.',
    );
  }

  @override
  void dispose() => _closed = true;
}
