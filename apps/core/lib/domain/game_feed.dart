import 'dart:convert';

import 'project.dart';

const _repository = 'khonager/core';
const _web = 'https://github.com/$_repository';
const gameFeedLimit = 256 * 1024;

void _check(bool valid) {
  if (!valid) throw const FormatException('Invalid public game catalog.');
}

void _fields(Map row, Set<String> names) =>
    _check(row.length == names.length && row.keys.every(names.contains));

bool _positive(Object? x, int max) => x is int && x > 0 && x <= max;

final _version = RegExp(
  r'^(0|[1-9]\d{0,5})\.(0|[1-9]\d{0,5})\.(0|[1-9]\d{0,5})$',
);
final _digest = RegExp(r'^sha256:[a-f0-9]{64}$');
final _commit = RegExp(r'^[a-f0-9]{40}$');
final _newGame = RegExp(r'^game-[a-z0-9][a-z0-9-]{0,36}$');
final _title = RegExp(r'^[A-Za-z0-9][A-Za-z0-9 ._-]{0,47}$');

/// Only public Linux Development builds. No paths, repositories, command
/// lines, auth choices or URLs come from the network.
class GameRecord {
  GameRecord._(this.id, this.title, this.version, this.archive, this.release);
  final String id, version;
  final String? title;
  final Map<String, dynamic> archive;
  final Release release;
  bool get eos => id == 'elemental';

  String get runnerDigest => eos
      ? 'sha256:282e94c68452b889e85f8ce42bc08ddc3bab8fce0633c567ddd4856c02e1942a'
      : 'sha256:b82e14a8372e07ac58abf333459175bbe2c156e2c66258390dcc7adb4900a535';

  Project get newProject => Project(
    id: id,
    name: title!,
    category: 'Games',
    description: 'Public Linux Development preview.',
    repository: _repository,
    linuxX64: {
      'schema': 1,
      'private': false,
      'catalogDevelopment': true,
      'asset': '$id-{version}-Linux-x86_64.tar.gz',
      'executable': '$id-Linux/$id.x86_64',
      'files': ['$id-Linux/$id.pck'],
    },
  );

  bool supports(Project project) {
    if (project.id != id) return false;
    if (eos) return project.developmentFeed;
    if (id == 'shadow-strike-arena') {
      final pin = project.linuxX64?['publicRevision'];
      return project.repository == 'khonager/ShadowStrikeArena' &&
          pin is Map &&
          (compareAvailableVersion(pin['version'], version) == 1 ||
              (pin['version'] == version &&
                  pin['digest'] == archive['digest']));
    }
    return project.repository == _repository &&
        project.linuxX64?['catalogDevelopment'] == true &&
        project.name == title;
  }

  factory GameRecord.parse(Map row, Set<int> ids) {
    final id = row['id'] as String, version = row['version'] as String;
    final tag = row['tag'] as String, sha = row['sha'] as String;
    final eos = id == 'elemental', shadow = id == 'shadow-strike-arena';
    final extra = !eos && !shadow;
    _fields(row, {'id', 'version', 'tag', 'sha', 'assets', if (extra) 'title'});
    if (extra) {
      _check(
        _newGame.hasMatch(id) &&
            _title.hasMatch(row['title']) &&
            row['title'].trim() == row['title'],
      );
    }
    _check(
      _version.hasMatch(version) &&
          version != '0.0.0' &&
          tag == (eos ? '$id-$version-dev.1' : '$id-$version') &&
          _commit.hasMatch(sha) &&
          sha != '0' * 40,
    );
    final label = version.endsWith('.0')
        ? version.substring(0, version.length - 2)
        : version;
    final stem = 'Elemental-Crossing-v$label';
    final prefix = shadow ? 'ShadowStrikeArena' : id;
    final archive = eos
        ? '$stem-Linux.tar.gz'
        : '$prefix-$version-Linux-x86_64.tar.gz';
    final manifest = eos ? '$stem.delta.json' : '$id.delta.json';
    final files = row['assets'] as List;
    _check(files.isNotEmpty && files.length <= 66);
    final assets = <String, Map<String, dynamic>>{};
    final patch = eos
        ? RegExp(
            r'^Elemental-Crossing-v\d{1,6}\.\d{1,6}(?:\.\d{1,6})?-to-v' +
                RegExp.escape(label) +
                r'\.coredelta$',
          )
        : RegExp(
            '^${RegExp.escape(id)}'
            r'-(?:[0-9]|[1-5][0-9]|6[0-3])\.coredelta$',
          );
    var patchBytes = 0;
    for (final a in files.cast<Map<String, dynamic>>()) {
      _fields(a, {'name', 'id', 'digest', 'size'});
      final name = a['name'] as String;
      final limit = name == archive
          ? 512 << 20
          : name == manifest
          ? 65536
          : eos && name == '$stem-LAB.md'
          ? 1 << 20
          : eos && name == '$stem-Asset-Credits.txt'
          ? 256 << 10
          : patch.hasMatch(name)
          ? 32 << 20
          : 0;
      _check(
        !assets.containsKey(name) &&
            _positive(a['size'], limit) &&
            _positive(a['id'], 9007199254740991) &&
            ids.add(a['id']) &&
            _digest.hasMatch(a['digest']) &&
            a['digest'] != 'sha256:${'0' * 64}',
      );
      if (patch.hasMatch(name)) patchBytes += a['size'] as int;
      assets[name] = {
        for (final field in ['name', 'id', 'size', 'digest']) field: a[field],
        'state': 'uploaded',
        'url':
            'https://api.github.com/repos/$_repository/releases/assets/${a["id"]}',
        'browser_download_url': '$_web/releases/download/$tag/$name',
      };
    }
    _check(
      assets.containsKey(archive) &&
          patchBytes <= 32 << 20 &&
          (files.length == 1 ||
              (assets.containsKey(manifest) &&
                  patchBytes > 0 &&
                  (!eos || assets.containsKey('$stem-LAB.md')))),
    );
    final release = Release({
      'tag_name': tag,
      'target_commitish': sha,
      'draft': false,
      'prerelease': true,
      'html_url': '$_web/releases/tag/$tag',
      'assets': [
        for (final name in assets.keys.toList()..sort()) assets[name]!,
      ],
    }, deltaDigest: assets[manifest]?['digest']);
    return GameRecord._(id, row['title'], version, assets[archive]!, release);
  }
}

class GameFeed {
  GameFeed._(this.revision, this.entries);
  final int revision;
  final Map<String, GameRecord> entries;

  factory GameFeed.parse(String text, {GameFeed? previous}) {
    _check(utf8.encode(text).length <= gameFeedLimit);
    final data = jsonDecode(text) as Map;
    _fields(data, {'schema', 'channel', 'revision', 'games'});
    final games = data['games'] as List;
    _check(
      data['schema'] is int &&
          data['schema'] == 1 &&
          data['channel'] == 'development' &&
          // Revision zero is reserved for an offline bootstrap.
          ((previous == null &&
                  data['revision'] is int &&
                  data['revision'] == 0) ||
              _positive(data['revision'], 2147483647)) &&
          games.isNotEmpty &&
          games.length <= 32,
    );
    final entries = <String, GameRecord>{};
    final ids = <int>{};
    for (final game in games) {
      final record = GameRecord.parse(game, ids);
      _check(!entries.containsKey(record.id));
      entries[record.id] = record;
    }
    _check(
      entries.containsKey('elemental') &&
          entries.containsKey('shadow-strike-arena'),
    );
    final feed = GameFeed._(data['revision'], entries);
    if (previous != null) {
      _check(feed.revision >= previous.revision);
      if (feed.revision == previous.revision) {
        _check(entries.length == previous.entries.length);
      }
      for (final old in previous.entries.values) {
        final next = entries[old.id]!;
        final order = compareAvailableVersion(old.version, next.version);
        _check(
          next.title == old.title &&
              (order == 0
                  ? jsonEncode(next.release.json) ==
                        jsonEncode(old.release.json)
                  : order == 1 &&
                        feed.revision > previous.revision &&
                        next.archive['digest'] != old.archive['digest']),
        );
      }
    }
    return feed;
  }
}
