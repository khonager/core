// Developer tool only. No publisher token, GitHub CLI or write API in Core.
import 'dart:convert';
import 'dart:io';

import 'package:core_app/domain/game_feed.dart';
import 'package:core_app/platform/linux_archive.dart';
import 'package:http/http.dart' as http;

const _branch = 'catalog/development-v1';
const _repo = 'repos/khonager/core';
const _file = '$_repo/contents/games.json';
const _history = '$_repo/contents/eos-history-v1.json';

bool isMacArchive(String name) => RegExp(
  r'-macOS(?:-universal2?|-arm64|-x86_64)?\.(?:zip|dmg)$',
  caseSensitive: false,
).hasMatch(name);

/// Return null for an exact retry. The client parser enforces immutable
/// releases, strict version order, bounded sizes and distinct asset IDs.
String? appendEosHistory(String raw, Map row) {
  final previous = EosHistory.parse(raw);
  final next = jsonDecode(raw) as Map;
  final games = next['games'] as List;
  final retry = games.isNotEmpty && games.last['version'] == row['version'];
  if (retry) {
    games.last = row;
  } else {
    games.add(row);
    if (games.length > EosHistory.limit) games.removeAt(0);
    next['revision'] = previous.revision + 1;
  }
  final data = '${const JsonEncoder.withIndent('  ').convert(next)}\n';
  EosHistory.parse(data, previous: previous);
  return retry ? null : data;
}

typedef CatalogWrite = ({String path, String sha, String data});

/// Publish history first. Only games.json can advance the install target.
/// On an interrupted run, read fresh file SHAs and skip the exact history row.
Future<void> publishUpdates({
  required bool publish,
  required CatalogWrite? history,
  required CatalogWrite? games,
  required Future<void> Function(CatalogWrite) put,
}) async {
  if (!publish) return;
  if (history != null) await put(history);
  if (games != null) await put(games);
}

void check(bool ok, String message) {
  if (!ok) throw StateError(message);
}

Future<Map> read(String path) async {
  final result = await http
      .get(
        Uri.parse('https://api.github.com/$path'),
        headers: {'User-Agent': 'Core-catalog-publisher'},
      )
      .timeout(const Duration(seconds: 30));
  check(result.statusCode == 200, 'GitHub read failed (${result.statusCode}).');
  return jsonDecode(utf8.decode(result.bodyBytes)) as Map;
}

Future<void> verifyArchive(GameRecord game, File file) async {
  final dir = await Directory.systemTemp.createTemp('verify-core-title-');
  try {
    final id = game.id, v = game.version;
    final label = v.endsWith('.0') ? v.substring(0, v.length - 2) : v;
    final title = id == 'shadow-strike-arena' ? 'ShadowStrikeArena' : id;
    final root = game.eos ? 'Elemental-Crossing-v$label-Linux' : '$title-Linux';
    final exe = game.eos ? '$root/elemental' : '$root/$title.x86_64';
    final pack = game.eos ? '$root/elemental.pck' : '$root/$title.pck';
    final hashes = await extractGame(
      archive: file,
      target: Directory('${dir.path}/files'),
      files: {
        exe,
        pack,
        if (game.eos) ...{
          '$root/LICENSE',
          '$root/Asset Credits.txt',
          '$root/Audio-Credits.txt',
          '$root/ELEMENTAL-LAB.md',
        },
      },
      size: game.archive['size'],
      digest: game.archive['digest'],
      cancelled: () => false,
    );
    check(
      hashes[exe] == game.runnerDigest,
      'Runner is not in the client allowlist.',
    );
    final header = await File(
      '${dir.path}/files/$pack',
    ).openRead(0, 4).expand((b) => b).toList();
    check(ascii.decode(header) == 'GDPC', 'Missing game data.');
  } finally {
    await dir.delete(recursive: true);
  }
}

Future<void> main(List<String> args) async {
  final publish = args.isNotEmpty && args.last == '--publish';
  final input = publish ? args.sublist(0, args.length - 1) : args;
  if (input.length < 3 || input.length > 4) {
    stderr.writeln(
      'Usage: dart tool/publish_games.dart ID VERSION LOCAL_LINUX_ARCHIVE [TITLE] [--publish]',
    );
    exitCode = 64;
    return;
  }
  final id = input[0], v = input[1];
  check(
    RegExp(
          r'^(elemental|shadow-strike-arena|game-[a-z0-9][a-z0-9-]{0,36})$',
        ).hasMatch(id) &&
        RegExp(r'^\d{1,6}\.\d{1,6}\.\d{1,6}$').hasMatch(v),
    'Unexpected id or version.',
  );
  final tag = id == 'elemental' ? '$id-$v-dev.1' : '$id-$v';
  final old = await read('$_file?ref=$_branch');
  final raw = utf8.decode(
    base64Decode((old['content'] as String).replaceAll('\n', '')),
  );
  final baseline = GameFeed.parse(
    raw,
    previous: GameFeed.parse(File('assets/games-v1.json').readAsStringSync()),
  );
  final release = await read('$_repo/releases/tags/$tag');
  final ref = await read('$_repo/git/ref/tags/$tag');
  check(
    release['prerelease'] == true &&
        release['draft'] == false &&
        release['tag_name'] == tag &&
        release['html_url'] ==
            'https://github.com/khonager/core/releases/tag/$tag' &&
        ref['ref'] == 'refs/tags/$tag' &&
        ref['object']['type'] == 'commit',
    'Expected a published Development build with a commit tag.',
  );
  final sha = ref['object']['sha'];
  final assets = <Map<String, dynamic>>[];
  Map? windows;
  for (final a in release['assets'] as List) {
    final name = a['name'] as String;
    if (name.endsWith('.sha256') || isMacArchive(name)) {
      continue;
    }
    check(
      a['state'] == 'uploaded' &&
          a['browser_download_url'] ==
              'https://github.com/khonager/core/releases/download/$tag/$name' &&
          a['url'] ==
              'https://api.github.com/$_repo/releases/assets/${a["id"]}',
      'Unexpected asset.',
    );
    if (name.endsWith('-Windows.zip') || name.endsWith('-Windows-x86_64.zip')) {
      check(windows == null, 'Multiple Windows assets.');
      windows = a;
      continue;
    }
    assets.add({
      for (final key in ['name', 'id', 'size', 'digest']) key: a[key],
    });
  }
  assets.sort((a, b) => (a['name'] as String).compareTo(b['name']));
  final next = jsonDecode(raw) as Map;
  next['revision'] = baseline.revision + 1;
  final games = next['games'] as List;
  final row = {
    'id': id,
    if (id.startsWith('game-'))
      'title': input.length == 4 ? input.last : baseline.entries[id]?.title,
    'version': v,
    'tag': tag,
    'sha': sha,
    'assets': assets,
  };
  final index = games.indexWhere((g) => g['id'] == id);
  if (index < 0) {
    games.add(row);
  } else {
    games[index] = row;
  }
  final winFile = Platform.environment['CORE_WINDOWS_ARCHIVE'];
  if (winFile != null) {
    check(
      windows != null && (id == 'elemental' || id == 'shadow-strike-arena'),
      'Missing supported Windows release.',
    );
    final win = windows!;
    final title = id == 'elemental' ? 'elemental' : 'ShadowStrikeArena';
    final root = id == 'elemental'
        ? 'Elemental-Crossing-v${v.endsWith(".0") ? v.substring(0, v.length - 2) : v}-Windows'
        : 'ShadowStrikeArena-Windows';
    final dir = await Directory.systemTemp.createTemp('verified-windows-');
    try {
      final hashes = await extractGame(
        archive: File(winFile),
        target: dir,
        files: {
          '$root/$title.exe',
          '$root/$title.pck',
          if (id == 'elemental') '$root/LICENSE',
        },
        size: win['size'],
        digest: win['digest'],
        cancelled: () => false,
      );
      check(
        hashes['$root/$title.exe'] ==
            'sha256:582330ed96d4981bc408e6db5cf2c46033c5e46c43254f229a6ab1ee1711f9eb',
        'Unrecognized Windows runner.',
      );
      final docs = id == 'elemental'
          ? {
              'LICENSE',
              'ELEMENTAL-LAB.md',
              'BOSS-DESIGN-NOTES.md',
              'TRAVELER-CREDITS.txt',
              'Asset Credits.txt',
              'Audio-Credits.txt',
            }
          : {
              'Godot-License.txt',
              'Godot-Notices.txt',
              'Barlow-OFL.txt',
              'Inter-OFL.txt',
              'COMBOS.md',
              'AUDIO.md',
              'MOVES.md',
              'README.md',
              'APPLE.md',
              'LAN.md',
              'ANDROID.md',
            };
      check(
        hashes.length == docs.length + 2 &&
            docs.every((d) => hashes.containsKey('$root/$d')),
        'Windows file layout changed.',
      );
      final entry = {
        'game': id,
        'version': v,
        'tag': tag,
        for (final k in ['name', 'id', 'digest', 'size']) k: win[k],
        'pack': hashes['$root/$title.pck'],
      };
      final history = (next['windows'] ??= []) as List;
      final old = history
          .where((w) => w['game'] == id && w['version'] == v)
          .firstOrNull;
      if (old == null) {
        history.add(entry);
      } else {
        check(
          jsonEncode(old) == jsonEncode(entry),
          'Cannot replace a Windows release.',
        );
      }
    } finally {
      await dir.delete(recursive: true);
    }
  }
  final data = '${const JsonEncoder.withIndent('  ').convert(next)}\n';
  final record = GameFeed.parse(data, previous: baseline).entries[id]!;
  if (record.eos) {
    final metadata = await read(
      '$_repo/contents/distribution/elemental-$v.json?ref=$sha',
    );
    final manifest = jsonDecode(
      utf8.decode(
        base64Decode((metadata['content'] as String).replaceAll('\n', '')),
      ),
    );
    check(
      manifest['version'] == v &&
          manifest['name'] == 'Element of Survival' &&
          manifest['channel'] == 'Development' &&
          manifest['platform'] == 'Linux x86_64' &&
          manifest['asset'] == record.archive['name'] &&
          manifest['size'] == record.archive['size'] &&
          manifest['digest'] == record.archive['digest'] &&
          manifest['deltaDigest'] == record.release.deltaDigest,
      'Tag-pinned manifest differs from the release.',
    );
  }
  await verifyArchive(record, File(input[2]));
  final changed =
      baseline.entries[id]?.version != v ||
      baseline.windows.length != ((next['windows'] as List?)?.length ?? 0);
  CatalogWrite? history;
  if (record.eos) {
    // Never initialize over a missing/unreadable public history.
    final prior = await read('$_history?ref=$_branch');
    final content = utf8.decode(
      base64Decode((prior['content'] as String).replaceAll('\n', '')),
    );
    final updated = appendEosHistory(content, row);
    if (updated != null) {
      history = (path: _history, sha: prior['sha'] as String, data: updated);
    }
  }
  if (!changed && history == null) {
    stdout.writeln('$tag already verified. No change.');
    return;
  }
  if (!publish) stdout.write(changed ? data : raw);
  await publishUpdates(
    publish: publish,
    history: history,
    games: changed
        ? (path: _file, sha: old['sha'] as String, data: data)
        : null,
    put: (write) => _put(write, tag),
  );
}

Future<void> _put(CatalogWrite write, String tag) async {
  final child = await Process.start('gh', [
    'api',
    '--hostname',
    'github.com',
    '--method',
    'PUT',
    write.path,
    '--input',
    '-',
    '--jq',
    '.commit.sha',
  ], mode: ProcessStartMode.normal);
  final result = child.stdout.transform(utf8.decoder).join();
  final errors = child.stderr.drain<void>();
  child.stdin.write(
    jsonEncode({
      'message': 'Update $tag in ${write.path.split('/').last}',
      'sha': write.sha,
      'branch': _branch,
      'content': base64Encode(utf8.encode(write.data)),
    }),
  );
  await child.stdin.close();
  await errors;
  check(
    await child.exitCode == 0,
    'Publication failed. Check access and re-read the branch before retrying.',
  );
  stdout.write(await result);
}
