import 'dart:io';

import '../domain/game_feed.dart';
import '../domain/project.dart';
import '../platform/linux_archive.dart';
import 'linux_download.dart';
import 'linux_updates.dart';

/// The advertised size is an upper bound on assets, including metadata,
/// optional credits and notes. Never add the full archive to this budget.
class EosPlan {
  EosPlan._(this.steps, this.bytes);
  final List<LinuxBuild> steps;
  final int bytes;

  static int? _cost(Project p, String from, LinuxBuild to) {
    final release = to.preview;
    if (release == null ||
        (release.deltaDigest == null &&
            !(from == '0.22.0' && to.version == '0.23.0')) ||
        !to.dev ||
        to.local != null ||
        compareAvailableVersion(from, to.version) != 1) {
      return null;
    }
    String label(String v) => p.linuxPath('{version}', v);
    final stem = 'Elemental-Crossing-v${label(to.version)}';
    final pair = 'Elemental-Crossing-v${label(from)}-to-v${label(to.version)}';
    final sizes = {
      for (final a in (release.json['assets'] as List).whereType<Map>())
        if (a['name'] is String && a['size'] is int)
          a['name'] as String: a['size'] as int,
    };
    final patch = sizes['$pair.coredelta'];
    final meta =
        (to.runnerDigest == null ? null : sizes['$pair.delta.json']) ??
        sizes['$stem.delta.json'];
    final notes = sizes['$stem-LAB.md'];
    if (patch == null ||
        meta == null ||
        notes == null ||
        patch <= 0 ||
        patch > 64 << 20 ||
        patch > to.size ~/ 2 ||
        meta <= 0 ||
        meta > 65536 ||
        notes <= 0 ||
        notes > 1 << 20) {
      return null;
    }
    var cost = patch + meta + notes;
    for (final suffix in EosDelta.allowedCredits.values) {
      final n = sizes['$stem-$suffix'] ?? 0;
      if (n < 0 || n > EosDelta.creditsLimit) return null;
      cost += n;
    }
    return cost;
  }

  static EosPlan? find(
    Project p,
    LinuxBuild? target,
    Map? installed,
    Map<String, GameRecord> bridges,
  ) {
    if (!p.developmentFeed ||
        target == null ||
        !target.dev ||
        installed?['dev'] != true ||
        installed?['version'] is! String ||
        installed?['digest'] is! String) {
      return null;
    }
    final base = installed!['version'] as String;
    final direct = _cost(p, base, target);
    if (direct != null && direct < target.size) {
      return EosPlan._([target], direct);
    }
    if (target.runnerDigest == null ||
        bridges.isEmpty ||
        bridges[base]?.archive['digest'] != installed['digest']) {
      return null;
    }
    // History is version ordered. Keep the cheapest route for each
    // (version, hop count), preferring a direct update whenever available.
    final routes = <String, List<EosPlan>>{
      base: [EosPlan._([], 0)],
    };
    for (final build in [
      for (final game in bridges.values)
        if (game.eos &&
            compareAvailableVersion(base, game.version) == 1 &&
            compareAvailableVersion(game.version, target.version) == 1)
          LinuxBuild.catalog(game),
      target,
    ]) {
      final cheapest = <int, EosPlan>{};
      for (final old in routes.entries) {
        final cost = _cost(p, old.key, build);
        if (cost == null) continue;
        for (final prior in old.value) {
          final bytes = prior.bytes + cost;
          final hops = prior.steps.length + 1;
          if (hops > EosDeltaChain.maxSteps ||
              bytes > 64 << 20 ||
              bytes >= target.size ~/ 2 ||
              (cheapest[hops]?.bytes ?? target.size) <= bytes) {
            continue;
          }
          cheapest[hops] = EosPlan._([...prior.steps, build], bytes);
        }
      }
      if (cheapest.isNotEmpty) routes[build.version] = cheapest.values.toList();
    }
    final choices = routes[target.version];
    if (choices == null || target.version == base) return null;
    choices.sort((a, b) => a.bytes.compareTo(b.bytes));
    return choices.first;
  }

  Future<({File patch, LinuxDelta delta})> download(
    Project project,
    Map base,
    LinuxDownload transfer,
    void Function(int) progress,
  ) async {
    final parts = <({File patch, EosDelta delta})>[];
    var receipt = base;
    var completed = 0;
    for (final build in steps) {
      final offset = completed;
      final update = await linuxUpdate(
        project,
        build,
        receipt,
        transfer,
        progress: (n) {
          completed = offset + n;
          progress(completed);
        },
      );
      if (update == null || update.delta is! EosDelta) {
        throw const FormatException(
          'No compatible patch for this installation.',
        );
      }
      parts.add((patch: update.patch, delta: update.delta as EosDelta));
      receipt = {'version': build.version, 'digest': build.digest, 'dev': true};
    }
    return (
      patch: parts.last.patch,
      delta: parts.length == 1 ? parts.single.delta : EosDeltaChain(parts),
    );
  }
}
