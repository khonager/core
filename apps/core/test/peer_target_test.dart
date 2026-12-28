import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:core_app/data/github.dart';
import 'package:core_app/data/peer_target.dart';
import 'package:core_app/domain/project.dart';
import 'package:core_app/platform/direct_peer.dart';
import 'package:core_app/platform/linux_archive.dart';
import 'package:core_app/platform/linux_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'eos_delta_test.dart' show old, next, stream, hash;

class _Releases extends GitHub {
  _Releases(this.row, http.Client client) : super(client: client);
  final Release Function() row;

  @override
  Future<List<Release>> releases(Project p, {bool revalidate = false}) async {
    expect(revalidate, isTrue);
    return [row()];
  }
}

Future<PeerIdentity> _identity(bool deck) async {
  String? stored;
  return PeerIdentity.load(
    deck: deck,
    read: () async => stored,
    save: (v) async {
      stored = v;
    },
  );
}

void main() {
  if (!LinuxStore.supported) return;
  test(
    'Paired Deck: approved first install, failed patch, then patch-only update',
    () async {
      final p = Project.fromJson(
        (jsonDecode(File('assets/catalog.json').readAsStringSync()) as List)
            .singleWhere((p) => p['id'] == 'elemental'),
      );
      final tmp = await Directory.systemTemp.createTemp('core-peer-delta-');
      addTearDown(() => tmp.delete(recursive: true));
      final store = LinuxStore(dataHome: tmp.path);
      const from = 'Elemental-Crossing-v0.40-Linux';
      const to = 'Elemental-Crossing-v0.41-Linux';
      const meta = 'Elemental-Crossing-v0.41.delta.json';
      const note = 'Elemental-Crossing-v0.41-LAB.md';
      const patch = 'Elemental-Crossing-v0.40-to-v0.41.coredelta';
      const readme = 'ELEMENTAL-LAB.md';
      final kept = {
        for (final name in EosDelta.kept)
          name: name == 'elemental'
              ? File('/usr/bin/true').readAsBytesSync()
              : utf8.encode(name),
      };
      Future<List<int>> tar(String dir, List<int> pack) async {
        Directory('${tmp.path}/$dir').createSync();
        for (final e in {
          ...kept,
          readme: utf8.encode(dir),
          'elemental.pck': pack,
        }.entries) {
          File('${tmp.path}/$dir/${e.key}').writeAsBytesSync(e.value);
        }
        final path = '${tmp.path}/$dir.tar.gz';
        expect(
          (await Process.run('tar', [
            '-czf',
            path,
            '-C',
            tmp.path,
            dir,
          ])).exitCode,
          0,
        );
        return File(path).readAsBytes();
      }

      Map spec(String path, List<int> bytes) => {
        'path': path,
        'size': bytes.length,
        'digest': hash(bytes),
      };
      final base = await tar(from, old);
      final full = await tar(to, next);
      final delta = gzip.encode(stream());
      final manifest = utf8.encode(
        jsonEncode({
          'schema': 'core-delta-1',
          'format': 'COREDEL1+gzip',
          'game': p.name,
          'base_tag': 'elemental-0.40.0-dev.1',
          'base_version': '0.40.0',
          'target_tag': 'elemental-0.41.0-dev.1',
          'target_version': '0.41.0',
          'patch': {...spec('', delta), 'asset': patch},
          'readme': {...spec(readme, utf8.encode(to)), 'asset': note},
          'base_pck': spec('elemental.pck', old),
          'target_pck': spec('elemental.pck', next),
          'platforms': {
            'linux': {
              'base_archive': spec('$from.tar.gz', base),
              'target_archive': spec('$to.tar.gz', full),
              'base_readme': spec(readme, utf8.encode(from)),
              'unchanged': [
                for (final f in kept.entries) spec(f.key, f.value),
                spec('launch.sh', [1]),
              ],
            },
          },
        }),
      );
      final client = await _identity(false);
      final deck = await _identity(true);
      for (final mode in [
        'install',
        'declined',
        'pin missing',
        'pin changed',
        'revoked',
        'no direct patch',
        'corrupt',
        'valid',
      ]) {
        final first = mode == 'install';
        final version = first ? '0.40.0' : '0.41.0';
        final tag = 'elemental-$version-dev.1';
        final assets = first
            ? {'$from.tar.gz': base}
            : {
                '$to.tar.gz': full,
                meta: mode == 'no direct patch'
                    ? utf8.encode(
                        utf8.decode(manifest).replaceAll('0.40.0', '0.39.0'),
                      )
                    : manifest,
                note: utf8.encode(to),
                patch: delta,
              };
        final downloads = <String>[];
        var approved = false;
        final github = _Releases(
          () {
            var id = 0;
            return Release(
              {
                'tag_name': tag,
                'target_commitish': 'a' * 40,
                'prerelease': true,
                'draft': false,
                'html_url': '${p.githubUrl}/releases/tag/$tag',
                'assets': [
                  for (final f in assets.entries)
                    {
                      'name': f.key,
                      'size': f.value.length,
                      'digest': hash(f.value),
                      'id': ++id,
                      'state': 'uploaded',
                      'url':
                          'https://api.github.com/repos/khonager/core/releases/assets/$id',
                      'browser_download_url':
                          '${p.githubUrl}/releases/download/$tag/${f.key}',
                    },
                ],
              },
              deltaDigest: first || mode == 'pin missing'
                  ? null
                  : mode == 'pin changed' && approved
                  ? hash(next)
                  : hash(assets[meta]!),
            );
          },
          MockClient((r) async {
            expect(approved, isTrue);
            expect(r.headers.containsKey('Authorization'), isFalse);
            final name = r.url.pathSegments.last;
            downloads.add(name);
            return http.Response.bytes(
              mode == 'corrupt' && name == patch
                  ? List.filled(delta.length, 0)
                  : assets[name]!,
              200,
            );
          }),
        );
        final receiver = PeerTarget(
          p,
          store,
          Directory('${tmp.path}/cache'),
          github,
        );
        final ready = Completer<int>();
        final address = InternetAddress.loopbackIPv4;
        final server = receiver.run(
          DirectPeer(deck, localTest: true),
          address,
          await client.controllerCode(),
          {first ? 'install' : 'update'},
          ready.complete,
          (old, offer) async {
            expect(old, first ? 'Not installed' : '0.40.0');
            expect(offer.version, version);
            return approved = mode != 'declined';
          },
          (_) {},
          stillPaired: () async => !(mode == 'revoked' && approved),
        );
        final request = DirectPeer(client, localTest: true).ask(
          address,
          await ready.future,
          deck.deckCode,
          version: version,
          install: first,
        );
        if (mode == 'revoked') {
          await expectLater(request, throwsStateError);
          expect((await server)['state'], 'rejected');
          expect(downloads, isEmpty);
          github.client.close();
          continue;
        }
        final response = await request;
        expect(await server, response);
        final ok = first || mode == 'valid';
        expect(response['state'], ok ? 'installed' : 'rejected', reason: mode);
        expect(
          (await store.installed(p.id))?['digest'],
          hash(mode == 'valid' ? full : base),
        );
        expect(downloads, switch (mode) {
          'install' => ['$from.tar.gz'],
          'no direct patch' => [meta],
          'corrupt' => [meta, note, patch],
          'valid' => [patch], // retry reuses the verified manifest and notes
          _ => <String>[],
        }, reason: mode);
        if (['corrupt', 'pin missing', 'no direct patch'].contains(mode)) {
          expect(receiver.updateProblem, isNotNull);
        }
        github.client.close();
      }
    },
  );
}
