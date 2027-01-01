import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:crypto/crypto.dart';

import 'lib/data/eos_plan.dart';
import 'lib/data/github.dart';
import 'lib/data/linux_download.dart';
import 'lib/domain/game_feed.dart';
import 'lib/domain/project.dart';
import 'lib/platform/linux_archive.dart';
import 'lib/platform/linux_store.dart';

const id = 'elemental',
    root = 'Elemental-Crossing-v0.66.5',
    v = '0.66.5',
    tag = 'elemental-0.66.5-dev.1';
const patchName = 'Elemental-Crossing-v0.66.4-to-v0.66.5.coredelta';
const metaName = '$root.delta.json',
    docName = '$root-LAB.md',
    fullName = '$root-Linux.tar.gz';
const allowed = {metaName, docName, patchName};
const oldDigest =
    'sha256:07832328049044b737cf0bd5ad9a7ef7c479c0ce1db39b890034a9fbdb3630fd';
const oldSha = '9b3d9f1ab227072338abc2976629f76503a586f0';
const baseUrl = 'https://github.com/khonager/core/releases/download/$tag/';
void check(bool ok, String label) {
  if (!ok) throw StateError(label);
}

Future<String> digest(File file) async =>
    'sha256:${await sha256.bind(file.openRead()).single}';

class Assets extends http.BaseClient {
  Assets(this.live, this.source);
  final bool live;
  final Directory source;
  final real = http.Client();
  int bytes = 0;
  final fetched = <String>{};
  bool redirect = false;
  @override
  Future<http.StreamedResponse> send(http.BaseRequest r) async {
    check(
      r.method == 'GET' &&
          !r.headers.containsKey('authorization') &&
          !r.followRedirects,
      'Release request policy',
    );
    final name = r.url.pathSegments.last;
    if (!redirect) {
      check(
        allowed.contains(name) &&
            r.url.toString() == '$baseUrl$name' &&
            fetched.add(name),
        'No fallback or duplicate allowed: $name',
      );
    } else {
      check(
        live &&
            r.url.scheme == 'https' &&
            {
              'release-assets.githubusercontent.com',
              'objects.githubusercontent.com',
            }.contains(r.url.host),
        'CDN',
      );
    }
    if (live) {
      final res = await real.send(r);
      redirect = [301, 302].contains(res.statusCode);
      if (redirect) return res;
      check(res.statusCode == 200, 'Unexpected status ${res.statusCode}');
      return http.StreamedResponse(
        res.stream.map((chunk) {
          bytes += chunk.length;
          return chunk;
        }),
        200,
        headers: res.headers,
      );
    }
    final f = File('${source.path}/$name');
    bytes += await f.length();
    return http.StreamedResponse(
      f.openRead(),
      200,
      contentLength: await f.length(),
    );
  }

  @override
  void close() => real.close();
}

Future<void> main(List<String> args) async {
  if (args.length < 3)
    throw ArgumentError(
      'verify.dart BASE_TAR ASSETS_DIR CORE_CATALOG [--live FEED_DIR] [--check-archives] [--smoke]',
    );
  final src = Directory(args[1]).absolute;
  File file(String name) => File('${src.path}/$name');
  final p = Project.fromJson(
    (jsonDecode(File(args[2]).readAsStringSync()) as List).singleWhere(
      (row) => row['id'] == id,
    ),
  );
  final live = args.contains('--live');
  final inputs = jsonDecode(file(metaName).readAsStringSync()) as Map;
  final packDigest = inputs['target_pck']['digest'] as String;
  check(packDigest == 'sha256:59ee89ed30e847fb7f7cfdb815c20278ac0e36e876f9a89bab6872cb1a855ebd','Pinned candidate');
  final bridges = <String, GameRecord>{};
  late GameRecord record;
  if (live) {
    final feed = args[args.indexOf('--live') + 1];
    final games = GameFeed.parse(File('$feed/games.json').readAsStringSync());
    final hist = EosHistory.parse(
      File('$feed/eos-history-v1.json').readAsStringSync(),
    );
    record = games.entries[id]!;
    bridges.addAll(hist.entries);
    check(
      games.windows.lastWhere((e) => e.game == id).pack == packDigest &&
          record.version == v &&
          bridges[v]?.archive['digest'] == record.archive['digest'],
      'Live catalog',
    );
    check(bridges['0.66.4']?.archive['digest'] == oldDigest, 'Wrong history');
  } else {
    final m = jsonDecode(file(metaName).readAsStringSync());
    final rows = <Map<String, dynamic>>[];
    for (final name in [...allowed, fullName]) {
      final archive = m['platforms']['linux']['target_archive'];
      rows.add({
        'name': name,
        'id': 100001 + rows.length,
        'size': name == fullName ? archive['size'] : await file(name).length(),
        'digest': name == fullName
            ? archive['digest']
            : await digest(file(name)),
      });
    }
    final candidate = {
      'id': id,
      'version': v,
      'tag': tag,
      'sha': 'a' * 40,
      'assets': rows,
    };
    final raw = File('games.json').readAsStringSync();
    final rawHistory = File('eos-history-v1.json').readAsStringSync();
    final games = jsonDecode(raw) as Map;
    final history = jsonDecode(rawHistory) as Map;
    final ws = file('$root-Windows.zip');
    games['revision']++;
    final winDigest = await digest(ws);
    games['windows'].add({'game':id, 'version':v, 'tag':tag, 'name':'$root-Windows.zip', 'id':100010, 'size':await ws.length(), 'digest':winDigest, 'pack':packDigest});
    final gameRows = games['games'] as List;
    gameRows[gameRows.indexWhere((x)=>x['id']==id)] = candidate;
    history['revision']++;
    final rowsBefore = history['games'] as List;
    check(rowsBefore.last['version'] == '0.66.4' &&
          !rowsBefore.any((row) => row['version'] == v), 'No duplicate or missing parent');
    if (rowsBefore.length == EosHistory.limit) rowsBefore.removeAt(0);
    history['games'].add(candidate);
    final baseline = GameFeed.parse(raw);
    final parsed = GameFeed.parse(jsonEncode(games),previous:baseline);
    final hist = EosHistory.parse(jsonEncode(history),previous:EosHistory.parse(rawHistory));
    record=parsed.entries[id]!;
    bridges.addAll(hist.entries);
    check(parsed.windows.last.pack==packDigest && parsed.windows.last.version==v && parsed.windows.last.digest==winDigest && bridges[v]?.archive['digest']==record.archive['digest'] && record.supports(p),'Catalog fixture');
    print('Proposed feed ${parsed.revision}, history ${hist.revision}, fixture IDs/commit. Windows: $winDigest');
  }
  final parent = bridges['0.66.4']!;
  check(parent.archive['digest'] == oldDigest &&
      parent.release.json['target_commitish'] == oldSha, 'Parent release pin');
  final build = LinuxBuild.catalog(record);
  final tmp = await Directory.systemTemp.createTemp('core-eos-066-');
  final net = Assets(live, src);
  try {
    final profile = Directory('${tmp.path}/profile')..createSync();
    final store = LinuxStore(dataHome: profile.path);
    const oldRoot = 'Elemental-Crossing-v0.66.4-Linux',
        targetRoot = '$root-Linux';
    final save =
        File(
            '${profile.path}/godot/app_userdata/Elemental - Crossing Lab/synthetic-keep',
          )
          ..createSync(recursive: true)
          ..writeAsStringSync('keep');
    List<String> required(String prefix) => [
      for (final name in [
        'elemental.pck',
        'LICENSE',
        'Asset Credits.txt',
        'Audio-Credits.txt',
        'ELEMENTAL-LAB.md',
      ])
        '$prefix/$name',
    ];
    await store.install(
      id: id,
      name: p.name,
      executable: '$oldRoot/elemental',
      requiredFiles: required(oldRoot),
      archive: File(args[0]),
      runnerDigest: record.runnerDigest,
      digest: oldDigest,
      size: 347136476,
      version: '0.66.4',
      dev: true,
      sha: oldSha,
      requireEmpty: true,
      cancelled: () => false,
    );
    final before = (await store.installed(id))!;
    final shortcut = await store.verifiedShortcut(id, before['executable']);
    final desktop = File(
      '${profile.path}/applications/khonager-core-elemental.desktop',
    );
    final desktopBefore = desktop.readAsStringSync();
    final plan = EosPlan.find(p, build, before, bridges);
    check(
      plan != null && plan.steps.length == 1 && plan.bytes < build.size ~/ 2,
      'Missing direct delta',
    );
    {
      // Five hops from .66.0 exceed the cap. Four from .66.1 are supported.
      const routes = {'0.66.0': 5, '0.66.1': 4, '0.66.2': 3, '0.66.3': 2};
      for (final entry in routes.entries) {
        final version = entry.key;
        final prev = bridges[version]!;
        final multi = EosPlan.find(p, build, {
          'version': version,
          'digest': prev.archive['digest'],
          'dev': true,
        }, bridges);
        if (entry.value > 4) {
          check(multi == null, 'Exceeded four-hop cap from $version');
          print('Plan only: $version -> $v requires full archive (five hops)');
          continue;
        }
        check(multi?.steps.length == entry.value, 'Missing chain from $version');
        print('Plan only: $version -> $v, ${multi!.steps.length} hops, ${multi.bytes} bytes');
      }
    }
    final download = LinuxDownload(
      GitHub(client: net),
      Directory('${tmp.path}/downloads'),
    );
    final step = await plan!.download(p, before, download, (_) {});
    check(
      net.bytes == plan.bytes && net.fetched.length == 3,
      'Unexpected network totals',
    );
    await store.install(
      id: id,
      name: p.name,
      executable: '$targetRoot/elemental',
      requiredFiles: required(targetRoot),
      archive: step.patch,
      delta: step.delta,
      runnerDigest: record.runnerDigest,
      expectedBaseDigest: oldDigest,
      expectedDevelopment: (version: '0.66.4', digest: oldDigest),
      digest: build.digest,
      size: build.size,
      version: v,
      dev: true,
      sha: build.sha,
      cancelled: () => false,
    );
    final after = (await store.installed(id))!;
    final files = after['files'] as Map;
    check(
      files.length == 8 &&
          files['$targetRoot/elemental.pck'] == packDigest &&
          after['version'] == v &&
          after['digest'] == build.digest &&
          after['sha'] == build.sha,
      'Receipt',
    );
    check(
      shortcut != null &&
          shortcut == await store.verifiedShortcut(id, after['executable']) &&
          desktopBefore == desktop.readAsStringSync(),
      'Shortcut',
    );
    check(save.readAsStringSync() == 'keep', 'Save fixture');
    print(
      '${live ? "PUBLIC" : "LOCAL"} Core update OK 0.66.4 -> $v, ${net.bytes} bytes, full blocked, eight files, stable launcher, synthetic save, $packDigest',
    );
    if (args.contains('--smoke')) {
      final bin = File(
        '${File(shortcut!).parent.path}/files/$targetRoot/elemental',
      );
      final smoke = await Process.run(
        bin.path,
        ['--headless', '--fixed-fps', '60', '--quit-after', '120'],
        workingDirectory: bin.parent.path,
        environment: {
          'HOME': profile.path,
          'XDG_DATA_HOME': profile.path,
          'XDG_CONFIG_HOME': profile.path,
          'XDG_CACHE_HOME': profile.path,
        },
      );
      final log = '${smoke.stdout}\n${smoke.stderr}';
      check(
        smoke.exitCode == 0 &&
            log.contains(
              'PROBE READY Elements of Survival shared world two players',
            ) &&
            !RegExp('SCRIPT ERROR|Parse Error|Failed to load').hasMatch(log),
        'Installed native smoke: $log',
      );
      check(save.readAsStringSync() == 'keep', 'Save after smoke');
      print('Installed native Linux startup reached the shared world.');
    }
    if (args.contains('--check-archives')) {
      final target = Directory('${tmp.path}/archives');
      final win = file('$root-Windows.zip');
      final names = {for (final name in files.keys) name as String};
      final extracted = await extractGame(
        archive: file(fullName),
        target: target,
        files: names,
        size: build.size,
        digest: build.digest,
        cancelled: () => false,
      );
      check(
        extracted.length == 8 &&
            names.every((name) => extracted[name] == files[name]),
        'Full and delta mismatch',
      );
      const winRoot = '$root-Windows';
      final rows = await extractGame(
        archive: win,
        target: target,
        files: {'$winRoot/elemental.exe', ...required(winRoot)},
        size: await win.length(),
        digest: await digest(win),
        cancelled: () => false,
      );
      check(
        rows.length == 8 && rows['$winRoot/elemental.exe'] == 'sha256:582330ed96d4981bc408e6db5cf2c46033c5e46c43254f229a6ab1ee1711f9eb',
        'Windows runner',
      );
      for (final name in names.where((n) => n != '$targetRoot/elemental')) {
        check(
          rows[name.replaceFirst(targetRoot, winRoot)] == files[name],
          'Windows content mismatch $name',
        );
      }
      print('Core extractGame archive equality OK for Linux and Windows.');
    }
  } finally {
    net.close();
    await tmp.delete(recursive: true);
  }
}
