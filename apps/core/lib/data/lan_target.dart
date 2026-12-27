import 'dart:async';
import '../domain/project.dart';
import '../platform/catalog_link.dart';
import 'library.dart';
import 'linux_game.dart';

// Only IDs in the bundled catalog. No peer-supplied project, executable,
// package, tag, repository or download URL ever reaches an installer.
const sharedProjects = {
  Item.elemental: 'elemental',
  Item.shadow: 'shadow-strike-arena',
  Item.odd: 'odd-shift',
  Item.currents: 'riverfold-currents',
  Item.tipstroke: 'tipstroke',
  Item.glowferry: 'glowferry',
  Item.originguessr: 'originguessr',
};
const androidItems = {Item.tipstroke, Item.glowferry, Item.originguessr};
final _digest = RegExp(r'^sha256:[0-9a-f]{64}$');

Target deckTarget(LinuxGame game, Confirm approve) {
  final id = game.project.id;
  final item = sharedProjects.keys.singleWhere((i) => sharedProjects[i] == id);
  final dev = game.dev;
  require(
    !androidItems.contains(item) && game.project.linuxX64?['schema'] == 1,
  );
  Future<Snapshot> inspect(Item i) async {
    require(i == item && game.dev == dev && !game.locked && !game.checking);
    final disk = await game.store.installed(id);
    require(!await game.store.running(id));
    final current = game.installed, build = game.offer;
    require(
      game.dev == dev &&
          !game.locked &&
          !game.checking &&
          game.problem == null &&
          disk?['digest'] == current?['digest'] &&
          disk?['version'] == current?['version'] &&
          disk?['dev'] == current?['dev'] &&
          (disk == null ||
              disk['dev'] == dev && _digest.hasMatch(disk['digest'])),
    );
    final ready =
        build != null &&
        build.dev == dev &&
        _digest.hasMatch(build.digest) &&
        build.size > 0 &&
        game.canInstall &&
        game.notice == null;
    return Snapshot(
      '$id/$dev/${disk?["digest"]}/${build?.digest}/${build?.size}',
      installed: disk?['version'],
      upgrade: ready ? build.version : null,
      launchable: disk != null,
    );
  }

  return Target(
    System.linux,
    {item: Permission.values.toSet()},
    inspect,
    (action, i, before, valid) async {
      // Link just re-read and verified the installed files after approval.
      require(
        i == item &&
            await valid() &&
            !game.locked &&
            !game.checking &&
            game.dev == dev &&
            game.problem == null,
      );
      final build = game.offer;
      require(
        before.binding ==
                '$id/$dev/${game.installed?["digest"]}/${build?.digest}/${build?.size}' &&
            game.installed?['version'] == before.installed,
      );
      if (action == Permission.launch) {
        require(before.launchable && game.installed != null);
        unawaited(game.play());
        return Receipt.launchRequested;
      }
      require(
        game.canInstall &&
            game.notice == null &&
            before.upgrade != null &&
            build?.version == before.upgrade &&
            action ==
                (before.installed == null
                    ? Permission.install
                    : Permission.update),
      );
      // Reuse the game's normal locked delta selection, fallback and atomic commit.
      unawaited(game.install());
      return Receipt.queued;
    },
    approve,
    development: dev,
  );
}

Target androidTarget(
  Library lib,
  Confirm approve, {
  Item item = Item.tipstroke,
}) {
  require(lib.device.android && androidItems.contains(item));
  final p = lib.projects.singleWhere((v) => v.id == sharedProjects[item]);
  final pkg = p.packageId!;
  final key = lib.updateKey(p, true);
  final preview = p.gameDelivery?['androidPreview'];
  final tip = item == Item.tipstroke;
  require(
    p.devPackageId == null &&
        (tip
            ? pkg == 'dev.tipstroke.app' && p.repository == 'khonager/TipStroke'
            : preview != null && p.repository == 'khonager/core'),
  );
  Future<Snapshot> inspect(Item i) async {
    require(i == item);
    final data = await lib.device.status(key, pkg);
    final installed = data['version'] as String?,
        identity = data['identity'] as String?;
    require((installed == null) == (identity == null));
    final release = lib.compatibleReleases(p, true).firstOrNull;
    final asset = release == null
        ? null
        : lib.downloadApks(release, project: p).singleOrNull;
    final String? version = tip ? release?.version : preview['versionName'];
    final digest = asset?['digest'];
    final trusted =
        asset != null &&
        asset['id'] is int &&
        asset['id'] > 0 &&
        asset['url'] ==
            'https://api.github.com/repos/${p.repository}/releases/assets/${asset['id']}' &&
        asset['browser_download_url'] ==
            'https://github.com/${p.repository}/releases/download/${release!.tag}/${asset['name']}' &&
        digest is String &&
        _digest.hasMatch(digest) &&
        asset['size'] is int &&
        asset['size'] > 0 &&
        release.json['draft'] != true &&
        (tip
            ? release.tag == 'dev' && asset['name'] == 'TipStroke-dev.apk'
            : release.tag == preview['tag'] &&
                  asset['id'] == preview['id'] &&
                  digest == preview['digest'] &&
                  asset['name'] == preview['name'] &&
                  asset['size'] == preview['size']);
    final ready =
        trusted &&
        version != null &&
        data['phase'] == 'none' &&
        !lib.autoUpdateEnabled(p, true) &&
        lib.preferences.getBool('autoUpdate.pending.$key') != true &&
        (installed == null ||
            (compareAvailableVersion(installed, version) ?? 0) > 0);
    final verified =
        trusted &&
        identity != null &&
        installed == version &&
        await lib.device.installedDigest(pkg, identity) == digest;
    return Snapshot(
      '$identity:$digest:$version:${asset?["size"]}:${asset?["id"]}',
      installed: installed,
      upgrade: ready ? version : null,
      launchable: verified,
    );
  }

  return Target(System.android, {item: Permission.values.toSet()}, inspect, (
    action,
    i,
    before,
    valid,
  ) async {
    require(i == item && await valid());
    if (action == Permission.launch) {
      require(before.launchable);
      final latest = await lib.device.status(key, pkg);
      final identity = latest['identity'] as String;
      require(
        before.binding.startsWith('$identity:') &&
            latest['version'] == before.installed &&
            await valid(),
      );
      await lib.device.launchApp(pkg);
      return Receipt.launchRequested;
    }
    require(
      before.upgrade != null &&
          action ==
              (before.installed == null
                  ? Permission.install
                  : Permission.update),
    );
    final release = lib.compatibleReleases(p, true).first;
    final asset = lib.downloadApks(release, project: p).single;
    final url = await lib.apkDownloadUrl(asset);
    final latest = await inspect(item);
    require(
      latest.binding == before.binding &&
          latest.upgrade == before.upgrade &&
          latest.installed == before.installed &&
          await valid(),
    );
    await lib.device.download(
      key,
      asset['name'],
      url,
      pkg,
      releaseTag: release.tag,
      asset: asset,
    );
    await lib.pollDevice();
    // The owner finishes in Details. This does not create auto-install consent.
    return Receipt.queued;
  }, approve);
}
