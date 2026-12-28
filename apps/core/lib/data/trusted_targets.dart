import 'package:flutter/foundation.dart' show TargetPlatform;

import '../domain/project.dart';
import '../platform/catalog_link.dart';
import '../platform/linux_store.dart';
import 'lan_target.dart';
import 'library.dart';
import 'linux_game.dart';
import 'windows_games.dart';

/// Only the device's own catalog maps wire IDs to apps. The caller checks
/// signed peer permissions and passes the owner's per-device item allowlist.
class TrustedTargets {
  TrustedTargets(this.library, this.games)
    : windows = library.device.windows ? WindowsGames(library) : null;

  final Library library;
  final List<LinuxGame> games;
  final WindowsGames? windows;
  int _generation = 0;
  bool _disposed = false;

  System get system {
    if (library.device.android) return System.android;
    if (library.device.windows) return System.windows;
    if (library.device.host == TargetPlatform.linux) return System.linux;
    throw StateError('This platform can only manage other devices.');
  }

  Project? _project(Item item) =>
      library.projects.where((p) => p.id == sharedProjects[item]).singleOrNull;

  String title(Item item) =>
      _project(item)?.name ?? sharedProjects[item] ?? item.name;

  LinuxGame _game(Item item) =>
      games.singleWhere((g) => g.project.id == sharedProjects[item]);

  List<Item> get available => [
    if (!_disposed)
      for (final item in sharedProjects.keys)
        if (_supports(item)) item,
  ];

  bool _supports(Item item) {
    final p = _project(item);
    if (p == null) return false;
    final device = library.device;
    if (device.android) {
      return androidItems.contains(item) &&
          p.packageId != null &&
          library.supportsAndroidVersion(p);
    }
    if (device.windows) {
      return device.windowsX64 && windowsTitles.containsKey(item);
    }
    return device.host == TargetPlatform.linux &&
        LinuxStore.supported &&
        !androidItems.contains(item) &&
        p.linuxX64?['schema'] == 1 &&
        games.where((g) => g.project.id == p.id).singleOrNull != null;
  }

  bool Function() _live(bool Function() active) {
    final revision = _generation;
    return () => !_disposed && revision == _generation && active();
  }

  Future<bool> _compatible(Project p) async {
    if (p.singleApkAbis.isEmpty) return true;
    final abis = await library.device.supportedAbis();
    return abis.any(p.singleApkAbis.contains);
  }

  /// Local status only. No catalog refresh, credentials, package paths, asset
  /// URLs or pending jobs. Availability does not authorize an action.
  Future<List<({Item item, String? version, bool development})>> inventory(
    Set<Item> allowed,
    bool Function() active,
  ) async {
    final live = _live(active);
    require(live());
    final scope = Set<Item>.of(allowed);
    final rows = <({Item item, String? version, bool development})>[];
    for (final item in available.where(scope.contains)) {
      require(live() && allowed.contains(item));
      final p = _project(item)!;
      String? version;
      bool development;
      switch (system) {
        case System.android:
          final compatible = await _compatible(p);
          require(live() && allowed.contains(item));
          if (!compatible) continue;
          // Validate the same package mapping as a request. Status needs
          // only PackageManager, not APK hashing or any release metadata.
          // Development is the route, not a claim of package provenance.
          final target = androidTarget(
            library,
            (_, _, _, _) async => false,
            item: item,
          );
          final status = await library.device.status(
            library.updateKey(p, target.development),
            p.packageId,
          );
          version = status['version'] as String?;
          require((version == null) == (status['identity'] == null));
          development = target.development;
        case System.windows:
          version = await windows!.installed(item);
          development = version == null
              ? library.prefersDevelopment(p)
              : p.distributionDev;
        case System.linux:
          final game = _game(item);
          // A receipt is enough to display a version. deckTarget performs
          // full verification again for every action.
          final entry = await game.store.localEntry(p.id);
          version = entry?['version'] as String?;
          development = entry == null ? game.dev : entry['dev'] as bool;
      }
      require(live() && allowed.contains(item));
      // Snapshot enforces the same restricted version syntax as Link.
      final snapshot = Snapshot(p.id, installed: version);
      rows.add((
        item: item,
        version: snapshot.installed,
        development: development,
      ));
    }
    require(live() && rows.every((row) => allowed.contains(row.item)));
    return rows;
  }

  /// Resolve one authenticated, approved catalog item on the target. Reuse
  /// Core's normal release policy and target-specific precommit verification.
  Future<Target> resolve(
    Item item,
    Confirm confirm,
    bool Function() active,
  ) async {
    final live = _live(active);
    require(live() && available.contains(item));
    final p = _project(item)!;
    final Target target;
    switch (system) {
      case System.android:
        require(await _compatible(p) && live());
        await library.refreshProject(p, force: true, prepareUpdates: false);
        final state = library.states[p.id]!;
        require(live() && !state.loading && state.releaseError == null);
        target = androidTarget(library, confirm, item: item);
      case System.windows:
        target = await windows!.target(item, confirm);
      case System.linux:
        final game = _game(item);
        await game.refresh(force: false);
        require(live());
        target = deckTarget(game, confirm);
    }
    require(
      live() && target.system == system && target.supported.keys.single == item,
    );
    return Target(
      target.system,
      target.supported,
      (requested) async {
        require(live() && requested == item);
        final result = await target.inspect(requested);
        require(live());
        return result;
      },
      (action, requested, before, valid) async {
        require(live() && requested == item);
        return target.execute(
          action,
          requested,
          before,
          () async => live() && await valid() && live(),
        );
      },
      (id, action, requested, version) async =>
          live() &&
          requested == item &&
          await target.approve(id, action, requested, version) &&
          live(),
      development: target.development,
    );
  }

  void cancel() {
    _generation++;
    windows?.cancel();
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    windows?.dispose();
  }
}
