import 'dart:convert';
import 'dart:io';

import '../domain/project.dart';
import '../platform/linux_archive.dart';
import 'linux_download.dart';

/// The first release predates the optional deltaDigest in the commit manifest.
const _initialBase =
    'sha256:ef958e1658c6278b9da6f75b039f7138b7ece428ebe3011b6a2837a7f701201d';
const _initialTarget =
    'sha256:424c1bafa4878a56d65dee840199755806b0d419135f7017a786a5dc97584336';
const _initialManifest =
    'sha256:5c8c2214d2b1666fa14ca643aab372b9d1111e7020bd903fdabe5cb079bb0eb2';

Future<({File patch, LinuxDelta delta})?> linuxUpdate(
  Project project,
  LinuxBuild build,
  Map? installed,
  LinuxDownload transfer, {
  void Function(int)? progress,
}) async {
  var completed = 0;
  final release = build.preview;
  if (release == null ||
      build.local != null ||
      installed == null ||
      installed['dev'] != build.dev) {
    return null;
  }
  final base = installed['version'] as String;
  final version = build.version;
  final tag = release.tag;
  final assets = (release.json['assets'] as List).whereType<Map>();
  Future<File> fetch(
    String name,
    int limit, {
    String? digest,
    Map? spec,
  }) async {
    final a = assets.singleWhere((e) => e['name'] == name);
    final id = a['id'], size = a['size'], hash = a['digest'];
    final url = '${project.githubUrl}/releases/download/$tag/$name';
    if (id is! int ||
        id <= 0 ||
        size is! int ||
        size <= 0 ||
        size > limit ||
        hash is! String ||
        !RegExp(r'^sha256:[0-9a-f]{64}$').hasMatch(hash) ||
        a['state'] != 'uploaded' ||
        a['browser_download_url'] != url ||
        a['url'] !=
            'https://api.github.com/repos/${project.repository}/releases/assets/$id' ||
        (digest != null && hash != digest) ||
        (spec != null &&
            (spec['asset'] != name ||
                spec['size'] != size ||
                spec['digest'] != hash))) {
      throw const FormatException('Invalid delta asset');
    }
    final file = await transfer.fetch(
      project,
      LinuxBuild(
        version: version,
        dev: build.dev,
        digest: hash,
        size: size,
        assetId: id,
        publicDownload:
            project.repository == 'khonager/core' &&
                project.linuxX64?['private'] == false
            ? Uri.parse(url)
            : null,
      ),
      (n) => progress?.call(completed + n),
    );
    completed += size;
    progress?.call(completed);
    return file;
  }

  if (build.deltaDigest case final digest?) {
    if (!RegExp(r'^[a-z0-9_-]+$').hasMatch(project.id) ||
        !RegExp(r'^[A-Za-z0-9][A-Za-z0-9._+-]{0,100}$').hasMatch(tag)) {
      return null;
    }
    final meta = await fetch('${project.id}.delta.json', 65536, digest: digest);
    final m = jsonDecode(await meta.readAsString()) as Map;
    final from = m['base'], to = m['target'];
    if (m['schema'] != 'core-files-1' ||
        m['project'] != project.id ||
        m['channel'] != (build.dev ? 'development' : 'stable') ||
        from['version'] != base ||
        from['digest'] != installed['digest'] ||
        to['version'] != version ||
        to['tag'] != tag ||
        to['digest'] != build.digest ||
        to['size'] != build.size) {
      return null;
    }
    final rows = (m['files'] as List).cast<Map>();
    final inventory = installed['files'] as Map;
    if (rows.isEmpty || rows.length > 64 || rows.length != inventory.length) {
      return null;
    }
    final seen = <String>{};
    final patches = <String, File>{};
    int patchBytes = 0, size = 0;
    bool valid(Map entry, int limit) =>
        entry['size'] is int &&
        entry['size'] > 0 &&
        entry['size'] <= limit &&
        entry['digest'] is String &&
        RegExp(r'^sha256:[0-9a-f]{64}$').hasMatch(entry['digest']);
    for (final row in rows) {
      final path = row['path'] as String;
      checkGamePath(path);
      final a = row['base'] as Map, b = row['target'] as Map;
      if (!seen.add(path) ||
          inventory[path] != a['digest'] ||
          !valid(a, 512 << 20) ||
          !valid(b, 512 << 20)) {
        return null;
      }
      size += b['size'] as int;
      if (size > 1024 << 20) return null;
      if (a['digest'] == b['digest']) {
        if (a['size'] != b['size'] || row.containsKey('patch')) return null;
      } else {
        if (path == installed['executable'] || !valid(row['patch'], 32 << 20)) {
          return null;
        }
        patchBytes += row['patch']['size'] as int;
      }
    }
    if (patchBytes == 0 ||
        patchBytes > 32 << 20 ||
        patchBytes + await meta.length() >= build.size) {
      return null;
    }
    for (final (i, row) in rows.indexed) {
      if (row['patch'] case final Map patch) {
        final name = '${project.id}-$i.coredelta';
        patches[row['path']] = await fetch(
          name,
          32 << 20,
          spec: {...patch, 'asset': name},
        );
      }
    }
    return (
      patch: meta,
      delta: FileDelta(
        project.id,
        build.dev,
        base,
        version,
        installed['digest'],
        build.digest,
        rows,
        patches,
      ),
    );
  }
  if (!project.developmentFeed || !build.dev) return null;
  if (!RegExp(r'^\d+\.\d+\.\d+$').hasMatch(base) ||
      base.length > 32 ||
      (compareAvailableVersion(base, version) ?? 0) <= 0) {
    return null;
  }
  final initial =
      base == '0.22.0' &&
      version == '0.23.0' &&
      installed['digest'] == _initialBase &&
      build.digest == _initialTarget;
  final pin = initial ? _initialManifest : release.deltaDigest;
  if (pin == null) return null;

  String label(String v) => project.linuxPath('{version}', v);
  final stem = 'Elemental-Crossing-v${label(version)}';
  // Only a catalog release pins the digests of additional base manifests.
  final other =
      'Elemental-Crossing-v${label(base)}-to-v${label(version)}.delta.json';
  final alt = build.runnerDigest == null
      ? null
      : assets.where((a) => a['name'] == other).singleOrNull;
  final metadata = alt == null
      ? await fetch('$stem.delta.json', 65536, digest: pin)
      : await fetch(other, 65536, digest: alt['digest'] as String);
  final m = jsonDecode(await metadata.readAsString()) as Map;
  if (m['schema'] != 'core-delta-1' ||
      m['format'] != 'COREDEL1+gzip' ||
      m['game'] != project.name ||
      m['base_tag'] != 'elemental-$base-dev.1' ||
      m['target_tag'] != tag ||
      m['base_version'] != base ||
      m['target_version'] != version ||
      m['readme'] is! Map ||
      m['patch'] is! Map) {
    return null;
  }
  // The published 0.30 manifest repeats an older base_readme. For this
  // immutable pair only, check the notes actually shipped in the 0.29 tar.
  if (pin ==
      'sha256:1cf76fe9c63597f9d6f66973233ce990c572d7d14142292cb9fee6fe48ceeb8b') {
    if (installed['digest'] !=
            'sha256:d3fef9f2cfa8e7e35b038f818141227fe3840851ee65d22b2079a179255eb438' ||
        build.digest !=
            'sha256:f71f2c346e10047c3368eecda73aaf40932162c8647e4222bb1f179b47447ee7') {
      return null;
    }
    m['platforms']['linux']['base_readme'] = {
      'path': 'ELEMENTAL-LAB.md',
      'size': 37612,
      'digest':
          'sha256:bdafeea5780e10934fb348bac49f92cd3c11ab247e303d21383ea63c66b4e389',
    };
  }
  final linux = m['platforms']['linux'] as Map;
  if (alt != null ||
      linux.containsKey('base_archive') ||
      linux.containsKey('target_archive')) {
    final old = linux['base_archive'] as Map;
    final target = linux['target_archive'] as Map;
    if (old['digest'] != installed['digest'] ||
        old['path'] != 'Elemental-Crossing-v${label(base)}-Linux.tar.gz' ||
        target['path'] != '$stem-Linux.tar.gz' ||
        target['digest'] != build.digest ||
        target['size'] != build.size) {
      return null;
    }
  }
  final credits = <String, File>{};
  if (linux.containsKey('replacements')) {
    final rows = linux['replacements'];
    if (rows is! List ||
        rows.isEmpty ||
        rows.length > EosDelta.allowedCredits.length) {
      return null;
    }
    for (final row in rows) {
      final before = row['base'] as Map, after = row['target'] as Map;
      final name = before['path'] as String;
      final suffix = EosDelta.allowedCredits[name];
      if (suffix == null ||
          credits.containsKey(name) ||
          after['path'] != name ||
          before['size'] is! int ||
          before['size'] <= 0 ||
          before['size'] > EosDelta.creditsLimit ||
          before['digest'] == after['digest']) {
        return null;
      }
      credits[name] = await fetch(
        '$stem-$suffix',
        EosDelta.creditsLimit,
        spec: after,
      );
    }
  }
  final notes = await fetch('$stem-LAB.md', 1048576, spec: m['readme']);
  final patch = await fetch(
    'Elemental-Crossing-v${label(base)}-to-v${label(version)}.coredelta',
    (build.size ~/ 2).clamp(1, 64 * 1048576),
    spec: m['patch'],
  );
  return (
    patch: patch,
    delta: EosDelta(m, notes, base, version, credits: credits),
  );
}
