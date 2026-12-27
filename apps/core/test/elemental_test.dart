import 'dart:convert';
import 'dart:io';

import 'package:core_app/data/github.dart';
import 'package:core_app/data/library.dart';
import 'package:core_app/data/linux_download.dart';
import 'package:core_app/data/linux_game.dart';
import 'package:core_app/domain/project.dart';
import 'package:core_app/platform/device.dart';
import 'package:core_app/platform/linux_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Installed extends LinuxStore {
  _Installed() : super(dataHome: Directory.systemTemp.path);
  @override
  Future<Map<String, dynamic>> localEntry(String id) async => {
    'version': '0.3.0',
    'dev': true,
    'digest': 'sha256:${'a' * 64}',
  };
  @override
  Future<bool> running(String id) async => false;
}

void main() {
  final catalog =
      (jsonDecode(File('assets/catalog.json').readAsStringSync()) as List)
          .cast<Map<String, dynamic>>()
          .map(Project.fromJson)
          .toList();
  final game = catalog.singleWhere((p) => p.id == 'elemental');
  final core = catalog.singleWhere((p) => p.id == 'core');
  final seed = game.linuxX64!['developmentFeed'];
  const web = 'https://github.com/khonager/core/releases';
  Map<String, dynamic> release(String version, String label, {String? hash}) {
    final tag = 'elemental-$version-dev.1';
    final name = 'Elemental-Crossing-v$label-Linux.tar.gz';
    return {
      'tag_name': tag,
      'target_commitish': 'b' * 40,
      'html_url': '$web/tag/$tag',
      'prerelease': true,
      'draft': false,
      'published_at': '2026-12-27T11:00:00Z',
      'assets': [
        {
          'id': 123,
          'name': name,
          'state': 'uploaded',
          'digest': hash ?? seed['digest'],
          'size': seed['size'],
          'url':
              'https://api.github.com/repos/khonager/core/releases/assets/123',
          'browser_download_url': '$web/download/$tag/$name',
        },
      ],
    };
  }

  test(
    'Element of Survival accepts only public Development builds and preserves the initial pin',
    () {
      final valid = release('0.3.0', '0.3');
      LinuxBuild? choose(Map<String, dynamic> row, {bool dev = true}) =>
          LinuxBuild.latest(game, [Release(row)], dev, Directory('absent'));
      expect(core.includesRelease(Release(valid)), false);
      expect(choose(valid)?.digest, seed['digest']);
      expect(choose(valid, dev: false), isNull);
      expect(
        choose(release('0.3.0', '0.3', hash: 'sha256:${'f' * 64}')),
        isNull,
      );
      expect(choose(release('0.2.0', '0.2')), isNull);
      expect(choose(release('0.4.0', '0.3')), isNull);
      for (final change in [
        {'tag_name': 'other-0.4.0-dev.1'},
        {'prerelease': false},
        {'draft': true},
        {'target_commitish': 'unstable'},
      ]) {
        expect(choose({...valid, ...change}), isNull);
      }
    },
  );

  test(
    'newer public previews update without borrowing credentials or changing the installed launch path',
    () async {
      SharedPreferences.setMockInitialValues({});
      final lib = Library(
        preferences: await SharedPreferences.getInstance(),
        device: Device(),
        github: GitHub(
          client: MockClient((request) async {
            expect(request.headers['Authorization'], isNull);
            expect(request.url.path, '/repos/khonager/core/releases');
            return http.Response(
              jsonEncode([
                release('0.3.0', '0.3'),
                release('0.4.0', '0.4', hash: 'sha256:${'c' * 64}'),
              ]),
              200,
            );
          }),
        )..token = 'mock-only',
      );
      addTearDown(lib.dispose);
      final item = LinuxGame(lib, game, store: _Installed());
      addTearDown(item.dispose);
      await item.refresh();
      expect(item.dev, true);
      expect(item.isPrivate, false);
      expect(item.offer?.version, '0.4.0');
      expect(item.canInstall, true);
      expect(item.executable, 'Elemental-Crossing-v0.3-Linux/elemental');
      await item.select(false);
      expect(item.offer, isNull);
    },
  );
  test(
    'web previews use exact tag and immutable manifest, including annotated tags',
    () async {
      const tag = 'elemental-0.6.0-dev.1';
      const path = 'distribution/elemental-0.6.0.json';
      const repo = '/repos/khonager/core';
      final sha = 'd' * 40;
      const annotation = 'eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee';
      final row = release('0.6.0', '0.6')
        ..['target_commitish'] = 'distribution/elemental-0.6.0';
      for (final mode in [
        'direct',
        'annotated',
        'release branch',
        'other release',
        'wrong ref',
        'nested',
        'wrong tag',
        'wrong hash',
        'wrong size',
        'wrong version',
        'missing',
        'wrong branch',
        'wrong commit',
      ]) {
        final client = GitHub(
          client: MockClient((request) async {
            expect(request.headers['Authorization'], isNull);
            final commit = {'type': 'commit', 'sha': sha};
            final pointer = {'type': 'tag', 'sha': annotation};
            Object response;
            switch (request.url.path) {
              case '$repo/releases':
                response = [
                  {
                    ...row,
                    if (mode == 'release branch')
                      'target_commitish': 'release/elemental-0.6.0',
                    if (mode == 'other release')
                      'target_commitish': 'release/elemental-0.7.0',
                    if (mode == 'wrong branch') 'target_commitish': 'main',
                    if (mode == 'wrong commit') 'target_commitish': 'a' * 40,
                  },
                ];
              case '$repo/git/ref/tags/$tag':
                response = {
                  'ref': mode == 'wrong ref'
                      ? 'refs/heads/main'
                      : 'refs/tags/$tag',
                  'object': ['annotated', 'nested', 'wrong tag'].contains(mode)
                      ? pointer
                      : commit,
                };
              case '$repo/git/tags/$annotation':
                response = {
                  'sha': annotation,
                  'tag': mode == 'wrong tag' ? 'other' : tag,
                  'object': mode == 'nested' ? pointer : commit,
                };
              case '$repo/contents/$path':
                expect(request.url.queryParameters, {'ref': sha});
                if (mode == 'missing') return http.Response('', 404);
                final bytes = utf8.encode(
                  jsonEncode({
                    'version': mode == 'wrong version' ? '0.5.0' : '0.6.0',
                    'name': game.name,
                    'channel': 'Development',
                    'platform': 'Linux x86_64',
                    'asset': 'Elemental-Crossing-v0.6-Linux.tar.gz',
                    'deltaDigest': 'sha256:${'1' * 64}',
                    'size': mode == 'wrong size' ? 1 : seed['size'],
                    'digest': mode == 'wrong hash'
                        ? 'sha256:${'b' * 64}'
                        : seed['digest'],
                  }),
                );
                response = {
                  'type': 'file',
                  'encoding': 'base64',
                  'size': bytes.length,
                  'content': base64Encode(bytes),
                  'path': path,
                };
              default:
                fail('Unexpected request ${request.url}');
            }
            return http.Response(jsonEncode(response), 200);
          }),
        );
        final rows = await client.releases(game);
        final build = LinuxBuild.latest(game, rows, true, Directory('absent'));
        expect(
          build?.sha,
          ['direct', 'annotated', 'release branch'].contains(mode) ? sha : null,
          reason: mode,
        );
        if (mode == 'release branch') {
          expect(build?.preview?.deltaDigest, 'sha256:${'1' * 64}');
          expect(
            LinuxBuild.latest(game, rows, false, Directory('absent')),
            isNull,
          );
        }
        expect(row['target_commitish'], 'distribution/elemental-0.6.0');
        client.client.close();
      }
    },
  );
  test(
    'EOS stops at the highest verified version before older rate limits',
    () async {
      SharedPreferences.setMockInitialValues({});
      const sha = 'a5db0a08a878ef1932cdfa4b6ec3c756893c3b23';
      const digest =
          'sha256:ed510c1a5bf1062262fbe7fdfe1514fd2c4b65e98558a93469334a6b9d438f94';
      const path = 'distribution/elemental-0.15.0.json';
      const tag = 'elemental-0.15.0-dev.1';
      final latest = release('0.15.0', '0.15', hash: digest)
        ..['target_commitish'] = 'distribution/elemental-0.15.0';
      latest['assets'][0]['size'] = 308386229;
      final invalid = release('0.16.0', '0.16');
      invalid['assets'][0]['url'] = 'https://invalid.example/asset';
      final bytes = utf8.encode(
        jsonEncode({
          'name': game.name,
          'version': '0.15.0',
          'channel': 'Development',
          'platform': 'Linux x86_64',
          'asset': 'Elemental-Crossing-v0.15-Linux.tar.gz',
          'size': 308386229,
          'digest': digest,
        }),
      );
      var calls = 0;
      final lib = Library(
        preferences: await SharedPreferences.getInstance(),
        device: Device(),
        github: GitHub(
          client: MockClient((request) async {
            calls++;
            expect(request.headers['Authorization'], isNull);
            final uri = request.url;
            if (calls > 3) return http.Response('', 429);
            if (uri.path.endsWith('/releases')) {
              expect(uri.queryParameters, {'per_page': '100', 'page': '1'});
              return http.Response(
                jsonEncode([
                  release('0.9.0', '0.9'),
                  invalid,
                  latest,
                  release('0.14.0', '0.14'),
                ]),
                200,
              );
            }
            if (uri.path.endsWith('/git/ref/tags/$tag')) {
              return http.Response(
                jsonEncode({
                  'ref': 'refs/tags/$tag',
                  'object': {'type': 'commit', 'sha': sha},
                }),
                200,
              );
            }
            if (uri.path.endsWith('/contents/$path')) {
              expect(uri.queryParameters, {'ref': sha});
              return http.Response(
                jsonEncode({
                  'path': path,
                  'encoding': 'base64',
                  'type': 'file',
                  'size': bytes.length,
                  'content': base64Encode(bytes),
                }),
                200,
              );
            }
            return http.Response('', 429);
          }),
        ),
      );
      addTearDown(lib.dispose);
      final item = LinuxGame(lib, game, store: _Installed());
      addTearDown(item.dispose);
      await item.refresh();
      expect(calls, 3);
      expect(item.offer?.version, '0.15.0');
      expect(item.offer?.sha, sha);
      expect(item.offer?.digest, digest);
      expect(
        item.offer?.publicDownload.toString(),
        '$web/download/$tag/Elemental-Crossing-v0.15-Linux.tar.gz',
      );
      await item.refresh();
      expect(calls, 4);
      expect(item.offer?.version, '0.15.0');
      expect(item.notice, contains('limiting'));
    },
  );
}
