import 'dart:convert';

import 'game_feed.dart' show gameFeedLimit;

// The publisher can select releases. The app controls every launch location.
const _gameNames = {
  'elemental': 'Elemental',
  'shadow-strike-arena': 'ShadowStrikeArena',
  'odd-shift': 'OddShift',
  'glowferry': 'Glowferry',
  'pocket-parade': 'PocketParade',
  'gram-witness': 'GramWitness',
  'originguessr': 'OriginGuessr',
};
// The first Core for Mac client knows the original game, Core, TipStroke and
// ARM64 Trans formats. Other applications get their own versioned catalog so
// an incompatible new app cannot block an older client's self-update.
const additionalMacApps = {'typesync', 'majika', 'trace', 'unai'};
const _apps = {
  'unai': ('UNAI', 'UNAI', 'de.khonager.unai.macos.dev', 'UNAI'),
  'trans': ('Trans', 'trans', 'de.khonager.trans.macos.dev', 'trans'),
  'typesync': ('TypeSync', 'typesync', 'de.khonager.typesync', 'typesync'),
  'majika': ('Majika', 'majika', 'de.khonager.majika', 'majika'),
  'trace': ('Trace', 'Trace', 'de.khonager.trace.macos.dev', 'Trace'),
  'core': ('core', 'Core', 'dev.khonager.core', 'Core'),
  'tipstroke': ('TipStroke', 'TipStroke', 'dev.tipstroke.mac', 'TipStroke'),
};

void _require(bool valid) {
  if (!valid) throw const FormatException('Invalid macOS catalog');
}

class MacInstalled {
  const MacInstalled({required this.build, required this.version});
  final int build;
  final String version;
}

class MacRelease {
  const MacRelease({
    required this.id,
    required this.repo,
    required this.tag,
    required this.filename,
    required this.bundle,
    required this.bundleId,
    required this.executable,
    required this.version,
    required this.channel,
    required this.commit,
    required this.digest,
    required this.size,
    required this.assetId,
    required this.build,
    this.arch = 'universal2',
  });
  final String id, repo, tag, filename, bundle, bundleId, executable;
  final String version, channel, commit, digest, arch;
  final int size, assetId, build;
  bool get self => id == 'core';
  Uri get url =>
      Uri.https('github.com', '/$repo/releases/download/$tag/$filename');

  static MacRelease decode(Map<String, dynamic> r) {
    const keys = {
      'id',
      'repo',
      'tag',
      'filename',
      'bundle',
      'bundleId',
      'executable',
      'version',
      'channel',
      'commit',
      'sha256',
      'size',
      'assetId',
      'build',
      'arch',
    };
    _require(r.length == keys.length && r.keys.every(keys.contains));
    _require(r['channel'] == 'development');
    int number(String key, int max) {
      final n = r[key];
      _require(n is int && n > 0 && n <= max);
      return n;
    }

    String field(String key, RegExp re) {
      final s = r[key];
      _require(s is String && s.length <= 140 && re.hasMatch(s));
      return s;
    }

    final id = field('id', RegExp(r'^[a-z][a-z0-9-]{1,40}$'));
    final version = field(
      'version',
      RegExp(
        r'^(0|[1-9]\d{0,6})\.(0|[1-9]\d{0,6})\.(0|[1-9]\d{0,7})(?:-dev\.[1-9]\d{0,10})?$',
      ),
    );
    final tag = field('tag', RegExp(r'^[A-Za-z0-9][a-zA-Z0-9_.-]{0,89}$'));
    final filename = field(
      'filename',
      RegExp(r'^[A-Za-z0-9][a-zA-Z0-9_.-]{1,122}\.zip$'),
    );
    _require(!filename.contains('..') && !tag.contains('..'));
    final build = number('build', 2147483647);
    final appVariants = additionalMacApps.contains(id) || id == 'trans';
    final thin = r['arch'] == 'arm64';
    _require(
      thin
          ? appVariants && id != 'unai'
          : r['arch'] == 'universal2' && id != 'trans',
    );
    final suffix = thin ? 'arm64' : 'universal';
    final game = _gameNames[id];
    final app = _apps[id];
    if (game != null) {
      _require(
        r['repo'] == 'khonager/core' &&
            r['bundle'] == '$game.app' &&
            r['executable'] == game &&
            r['bundleId'] == 'org.khonager.${game.toLowerCase()}' &&
            RegExp(r'^mac-games-preview-[1-9]\d{0,7}$').hasMatch(tag) &&
            filename == '$game-$version-macOS-universal.zip',
      );
    } else if (app != null) {
      _require(
        r['repo'] == 'khonager/${app.$1}' &&
            r['bundle'] == '${app.$2}.app' &&
            r['bundleId'] == app.$3 &&
            r['executable'] == app.$4,
      );
      if (id == 'core') {
        _require(
          tag == 'macos-v$version-preview.$build' &&
              filename == 'Core-$version-preview.$build-macOS-universal.zip',
        );
      } else if (id == 'trace') {
        _require(
          tag == 'macos-v$version-dev.$build' &&
              filename == 'Trace-macOS-$suffix.zip',
        );
      } else if (appVariants) {
        final prefix = 'v$version-dev.$build-macos.';
        _require(
          tag.startsWith(prefix) &&
              RegExp(
                r'^[1-9]\d{0,18}\.[1-9]\d{0,4}$',
              ).hasMatch(tag.substring(prefix.length)) &&
              filename == '${app.$1}-$version-dev.$build-macOS-$suffix.zip',
        );
      } else {
        _require(
          tag == 'macos-v$version-dev.$build' &&
              filename == 'TipStroke-macOS-universal.zip',
        );
      }
    } else {
      throw const FormatException('Unknown macOS project');
    }
    return MacRelease(
      id: id,
      repo: r['repo'],
      arch: r['arch'],
      tag: tag,
      filename: filename,
      bundle: r['bundle'],
      bundleId: r['bundleId'],
      executable: r['executable'],
      version: version,
      channel: r['channel'],
      commit: field('commit', RegExp(r'^[a-f0-9]{40}$')),
      digest: field('sha256', RegExp(r'^[a-f0-9]{64}$')),
      size: number('size', 512 * 1024 * 1024),
      assetId: number('assetId', 9007199254740991),
      build: build,
    );
  }

  bool same(MacRelease o) =>
      id == o.id &&
      arch == o.arch &&
      repo == o.repo &&
      tag == o.tag &&
      filename == o.filename &&
      bundle == o.bundle &&
      bundleId == o.bundleId &&
      executable == o.executable &&
      version == o.version &&
      channel == o.channel &&
      commit == o.commit &&
      digest == o.digest &&
      size == o.size &&
      assetId == o.assetId &&
      build == o.build;

  bool advances(MacRelease old) {
    if (id != old.id ||
        old.arch != arch ||
        build <= old.build ||
        assetId == old.assetId ||
        tag == old.tag ||
        digest == old.digest) {
      return false;
    }
    List<int> parts(String v) =>
        v.replaceFirst('-dev.', '.').split('.').map(int.parse).toList();
    final a = parts(version), b = parts(old.version);
    for (var i = 0; i < 3; i++) {
      if (a[i] != b[i]) return a[i] > b[i];
    }
    return a.length == 3 || (b.length == 4 && a[3] >= b[3]);
  }
}

class MacFeed {
  MacFeed._(this.revision, this.entries);
  final int revision;
  final Map<String, MacRelease> entries;
  static MacFeed parse(String raw, {MacFeed? previous, bool apps = false}) {
    _require(raw.length <= gameFeedLimit);
    final data = jsonDecode(raw);
    _require(
      data is Map &&
          data.length == 3 &&
          data['schema'] == 'core-macos-1' &&
          data['revision'] is int &&
          data['revision'] >= 0 &&
          data['revision'] <= 2147483647 &&
          data['releases'] is List &&
          data['releases'].length <= 64,
    );
    final int rev = data['revision'];
    final rows = <String, MacRelease>{};
    final assets = <int>{};
    for (final record in data['releases']) {
      _require(record is Map<String, dynamic>);
      final row = MacRelease.decode(record);
      _require(additionalMacApps.contains(row.id) == apps);
      _require(!rows.containsKey(row.id) && assets.add(row.assetId));
      rows[row.id] = row;
    }
    _require((rev == 0) == rows.isEmpty);
    if (previous != null) {
      _require(
        rev >= previous.revision &&
            (rev > previous.revision || rows.length == previous.entries.length),
      );
      for (final old in previous.entries.values) {
        final next = rows[old.id];
        _require(
          next != null &&
              (next.same(old) ||
                  (rev > previous.revision && next.advances(old))),
        );
      }
    }
    return MacFeed._(rev, Map.unmodifiable(rows));
  }
}
