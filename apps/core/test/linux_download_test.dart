import 'dart:io';
import 'dart:convert';
import 'package:core_app/data/github.dart';
import 'package:core_app/data/linux_download.dart';
import 'package:core_app/domain/project.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const game = Project(
  id: 'party',
  name: 'Party',
  description: 'Game',
  repository: 'owner/game',
  linuxX64: {
    'schema': 1,
    'asset': 'Party-{version}-Linux-x86_64.tar.gz',
    'executable': 'game/party',
    'files': [],
  },
);

void main() {
  late Directory cache;
  setUp(() async {
    cache = await Directory.systemTemp.createTemp('core-cache-');
  });
  tearDown(() => cache.delete(recursive: true));
  final data = [1, 2, 3, 4, 5];
  final hash = 'sha256:${sha256.convert(data)}';
  final build = LinuxBuild(
    version: '1.2.0',
    dev: false,
    digest: hash,
    size: data.length,
    assetId: 12,
  );

  test(
    'frozen release pins keep the earlier seed and prefer a newer verified release',
    () async {
      final catalog =
          jsonDecode(await File('assets/catalog.json').readAsString()) as List;
      final project = Project.fromJson(
        catalog.firstWhere((row) => row['id'] == 'odd-shift'),
      );
      final spec = project.linuxX64!;
      final previous = spec['previous'].first;
      final next = spec['bundled'];
      await File('${cache.path}/${previous['name']}').create();
      expect(LinuxBuild.latest(project, [], false, cache)!.version, '1.0.0');
      Release release(Map spec) => Release({
        'tag_name': 'v1.1.0',
        'prerelease': false,
        'assets': [
          {...spec, 'id': 42},
        ],
      });
      expect(
        LinuxBuild.latest(
          project,
          [
            release({...next, 'size': 5}),
          ],
          false,
          cache,
        )!.version,
        '1.0.0',
      );
      final update = LinuxBuild.latest(project, [release(next)], false, cache)!;
      expect(update.version, '1.1.0');
      expect(update.assetId, 42);
      await File('${cache.path}/${next['name']}').create();
      expect(LinuxBuild.latest(project, [], false, cache)!.version, '1.1.0');
      expect(LinuxBuild.latest(project, [], true, cache), isNull);
    },
  );

  test(
    'matches only the exact trusted Linux template, SHA, architecture and channel',
    () {
      Release release(
        String version, {
        String? name,
        bool dev = false,
        String? digest,
      }) => Release({
        'tag_name': 'v$version',
        'prerelease': dev,
        'target_commitish': 'a' * 40,
        'assets': [
          {
            'name': name ?? 'Party-$version-Linux-x86_64.tar.gz',
            'id': 12,
            'size': 5,
            'digest': digest ?? hash,
          },
        ],
      });
      final releases = [
        release('1.2.0'),
        release('1.0.0'),
        release('2.0.0-dev.3', dev: true),
        release('3.0.0', name: 'Party-3.0.0-Linux-arm64.tar.gz'),
        release('4.0.0', name: 'Party-4.0.0-Linux-x86_64.tar.gz.sh'),
        release('5.0.0', digest: 'malformed'),
      ];
      final result = LinuxBuild.latest(game, releases, false, cache)!;
      expect(result.version, '1.2.0');
      expect(result.sha, 'a' * 40);
      expect(
        LinuxBuild.latest(game, releases, true, cache)!.version,
        '2.0.0-dev.3',
      );
      expect(LinuxBuild.latest(game, releases.skip(3), false, cache), isNull);
      expect(
        LinuxBuild.latest(
          const Project(
            id: 'web',
            name: 'Web',
            description: '',
            repository: 'owner/web',
          ),
          releases,
          false,
          cache,
        ),
        isNull,
      );
    },
  );

  test(
    'private assets resume via exact API id without sending credentials to storage',
    () async {
      var part = true;
      final github = GitHub(
        client: MockClient((r) async {
          expect(r.followRedirects, isFalse);
          expect(r.headers['Range'], part ? null : 'bytes=2-');
          if (r.url.host == 'api.github.com') {
            expect(r.url.path, '/repos/owner/game/releases/assets/12');
            expect(r.headers['Authorization'], 'Bearer fixture');
            return http.Response(
              '',
              302,
              headers: {
                'location':
                    'https://release-assets.githubusercontent.com/download',
              },
            );
          }
          expect(r.headers.containsKey('Authorization'), isFalse);
          if (part) return http.Response.bytes([1, 2], 200);
          return http.Response.bytes(
            [3, 4, 5],
            206,
            headers: {'content-range': 'bytes 2-4/5'},
          );
        }),
      )..token = 'fixture';
      await expectLater(
        LinuxDownload(github, cache).fetch(game, build, (_) {}),
        throwsA(isA<HttpException>()),
      );
      part = false;
      final file = await LinuxDownload(
        github,
        cache,
      ).fetch(game, build, (_) {});
      expect(await file.readAsBytes(), data);
    },
  );

  test(
    'unsafe redirects, corrupt data and cancelled requests never install',
    () async {
      for (final response in [
        http.Response(
          '',
          302,
          headers: {'location': 'https://example.com/unsafe'},
        ),
        http.Response.bytes([1, 2, 3, 4, 6], 200),
        http.Response.bytes([1, 2, 3, 4, 5, 6], 200),
      ]) {
        final download = LinuxDownload(
          GitHub(client: MockClient((_) async => response)),
          cache,
        );
        await expectLater(
          download.fetch(game, build, (_) {}),
          throwsFormatException,
        );
      }
      final download = LinuxDownload(
        GitHub(client: MockClient((_) async => http.Response.bytes(data, 200))),
        cache,
      );
      await expectLater(
        download.fetch(game, build, (_) => download.cancel()),
        throwsA(isA<HttpException>()),
      );
    },
  );
}
