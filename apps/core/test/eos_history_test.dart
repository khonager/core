import 'dart:convert';
import 'dart:io';

import 'package:core_app/data/eos_plan.dart';
import 'package:core_app/data/game_catalog.dart';
import 'package:core_app/data/linux_download.dart';
import 'package:core_app/domain/game_feed.dart';
import 'package:core_app/domain/project.dart';
import 'package:core_app/platform/linux_archive.dart';
import 'package:core_app/platform/catalog_cache_io.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'eos_delta_test.dart' show old, next, hash, n;

final project = Project.fromJson(
  (jsonDecode(File('assets/catalog.json').readAsStringSync()) as List)
      .singleWhere((p) => p['id'] == 'elemental'),
);
String digest(int v) => 'sha256:${v.toString().padLeft(64, 'a')}';
Map<String, dynamic> row(int v, {int size = 100}) {
  final stem = 'Elemental-Crossing-v0.$v';
  Map file(String name, int s, int id) => {
    'name': name,
    'size': s,
    'digest': digest(v),
    'id': 10 * v + id,
  };
  return {
    'id': 'elemental',
    'tag': 'elemental-0.$v.0-dev.1',
    'version': '0.$v.0',
    'sha': 'a' * 40,
    'assets': [
      file('$stem-Linux.tar.gz', 200000000, 1),
      file('$stem.delta.json', 110, 2),
      file('$stem-LAB.md', 75, 3),
      file('Elemental-Crossing-v0.${v - 1}-to-v0.$v.coredelta', size, 4),
    ],
  };
}

String history({int revision = 1, int last = 41, int size = 100}) =>
    jsonEncode({
      'schema': 1,
      'revision': revision,
      'channel': 'development',
      'games': [for (int v = 36; v <= last; v++) row(v, size: size)],
    });

void main() {
  test(
    'Only exact bases, ordered bridges and a bounded transfer reach the current target',
    () {
      final entries = EosHistory.parse(history()).entries;
      final current = LinuxBuild.catalog(entries['0.41.0']!);
      EosPlan? plan(
        int from, {
        String? sha,
        bool development = true,
        Map<String, GameRecord>? via,
      }) => EosPlan.find(project, current, {
        'version': '0.$from.0',
        'digest': sha ?? digest(from),
        'dev': development,
      }, via ?? entries);
      expect(plan(40, via: {})?.bytes, 285);
      expect(plan(39)?.bytes, 570);
      expect(plan(37)?.steps.map((v) => v.version), [
        '0.38.0',
        '0.39.0',
        '0.40.0',
        '0.41.0',
      ]);
      expect(plan(36), isNull);
      expect(plan(41), isNull);
      expect(plan(39, sha: digest(38)), isNull);
      expect(plan(39, development: false), isNull);
      expect(plan(39, via: {...entries}..remove('0.40.0')), isNull);
      expect(
        plan(38, via: EosHistory.parse(history(size: 34 << 20)).entries),
        isNull,
      );
    },
  );

  test(
    'Reject altered history, untrusted files and non-development records',
    () {
      final original = EosHistory.parse(history());
      for (final change in <void Function(dynamic)>[
        (d) => d['channel'] = 'stable',
        (d) => d['games'][0]['assets'][0]['url'] = 'https://example.org',
        (d) => d['games'][0]['assets'][1]['digest'] = digest(999),
        (d) => d['games'][0]['assets'][0]['name'] = '../evil',
        (d) => d['games'][1]['id'] = 'other',
        (d) => d['games'].removeLast(),
        (d) => d['games'] = d['games'].reversed.toList(),
      ]) {
        final d = jsonDecode(history());
        change(d);
        expect(
          () => EosHistory.parse(jsonEncode(d), previous: original),
          throwsA(anything),
        );
      }
      expect(() => EosHistory.parse(history(last: 44)), throwsFormatException);
      expect(
        () => EosHistory.parse(
          history(last: 40, revision: 2),
          previous: original,
        ),
        throwsFormatException,
      );
    },
  );

  test(
    'Anonymous single flight, conditional reuse and stale history cannot redirect current release',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      var calls = 0;
      final client = MockClient((r) async {
        expect(r.url, GameCatalog.endpoint.resolve('eos-history-v1.json'));
        expect(r.followRedirects, false);
        expect(r.headers.containsKey('Authorization'), false);
        calls++;
        if (calls == 1) {
          return http.Response(history(), 200, headers: {'etag': '"h1"'});
        }
        expect(r.headers['If-None-Match'], '"h1"');
        return calls == 2
            ? http.Response('', 304)
            : http.Response('invalid', 200);
      });
      final seed = File('assets/games-v1.json').readAsStringSync();
      final tmp = await Directory.systemTemp.createTemp('history-disk-');
      addTearDown(() => tmp.delete(recursive: true));
      final cache = LinuxCatalogCache(tmp);
      final c = GameCatalog(prefs, client, seed, cache: cache);
      final target = c.current.entries['elemental'];
      await Future.wait([c.loadBridges(), c.loadBridges(force: true)]);
      expect(calls, 1);
      expect(c.bridges.length, 6);
      expect(c.current.entries['elemental'], same(target));
      c.dispose();
      expect(cache.read(), isNull);
      expect(cache.eosHistory.read(), isNotNull);
      final restarted = GameCatalog(
        prefs,
        client,
        seed,
        cache: LinuxCatalogCache(tmp),
      );
      addTearDown(restarted.dispose);
      await restarted.loadBridges();
      expect(calls, 1);
      await restarted.loadBridges(force: true);
      expect(restarted.bridgesUnavailable, false);
      await restarted.loadBridges(force: true);
      expect(restarted.bridgesUnavailable, true);
      expect(restarted.bridges.length, 6);
      expect(calls, 3);
    },
  );

  test(
    'Two patches stage from the verified preceding output, never from a live intermediate install',
    () async {
      final tmp = await Directory.systemTemp.createTemp('eos-chain-');
      addTearDown(() => tmp.delete(recursive: true));
      final base = Directory('${tmp.path}/old')..createSync();
      const notes = 'ELEMENTAL-LAB.md', pack = 'elemental.pck';
      final packs = [old, next, utf8.encode('GDPCfinal')];
      String version(int i) => '0.${39 + i}.0';
      String root(int i) => EosDelta.folder(version(i));
      Map spec(String name, List<int> data) => {
        'path': name,
        'digest': hash(data),
        'size': data.length,
      };
      final files = {for (final s in EosDelta.kept) s: utf8.encode(s)};
      final inventory = {...files, pack: packs[0], notes: utf8.encode(root(0))};
      final receipt = {
        'dev': true,
        'version': version(0),
        'executable': '${root(0)}/elemental',
        'files': {
          for (final e in inventory.entries)
            '${root(0)}/${e.key}': hash(e.value),
        },
      };
      for (final e in inventory.entries) {
        File('${base.path}/${root(0)}/${e.key}')
          ..createSync(recursive: true)
          ..writeAsBytesSync(e.value);
      }
      final parts = <({File patch, EosDelta delta})>[];
      for (var i = 1; i < 3; i++) {
        final a = packs[i - 1], b = packs[i];
        final patch = File('${tmp.path}/patch$i')
          ..writeAsBytesSync(
            gzip.encode([
              ...ascii.encode('COREDEL1'),
              ...n(a.length),
              ...n(b.length),
              ...sha256.convert(a).bytes,
              ...sha256.convert(b).bytes,
              1,
              0,
              0,
              0,
              1,
              ...n(b.length),
              ...b,
            ]),
          );
        final doc = utf8.encode(root(i));
        final manifest = {
          'base_pck': spec(pack, a),
          'target_pck': spec(pack, b),
          'readme': spec(notes, doc),
          'platforms': {
            'linux': {
              'unchanged': [
                for (final e in files.entries) spec(e.key, e.value),
                spec('launch.sh', [0]),
              ],
              'base_readme': spec(notes, utf8.encode(root(i - 1))),
            },
          },
        };
        final file = File('${tmp.path}/readme$i')..writeAsBytesSync(doc);
        parts.add((
          patch: patch,
          delta: EosDelta(manifest, file, version(i - 1), version(i)),
        ));
      }
      Future<Map> stage(String path) => EosDeltaChain(parts).stage(
        patch: parts.last.patch,
        target: Directory('${tmp.path}/$path'),
        source: (s) => File('${base.path}/$s'),
        receipt: receipt,
        executable: '${root(2)}/elemental',
        cancelled: () => false,
      );
      final result = await stage('final');
      expect(result['${root(2)}/$pack'], hash(packs.last));
      expect(
        tmp.listSync().any((f) => f.path.split('/').last.startsWith('step-')),
        false,
      );
      parts.last.patch.writeAsBytesSync(gzip.encode([0]));
      await expectLater(stage('damaged'), throwsA(anything));
      expect(File('${base.path}/${root(0)}/$pack').readAsBytesSync(), old);
      expect(
        File('${tmp.path}/final/${root(2)}/$pack').readAsBytesSync(),
        packs.last,
      );
    },
  );
}
