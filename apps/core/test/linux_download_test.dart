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
      final hosted = spec['distribution'];
      await File('${cache.path}/${previous['name']}').create();
      expect(LinuxBuild.latest(project, [], false, cache)!.version, '1.0.0');
      Release release(Map spec) => Release({
        'tag_name': 'odd-shift-1.6.0',
        'target_commitish': hosted['sha'],
        'draft': false,
        'html_url': '${project.githubUrl}/releases/tag/odd-shift-1.6.0',
        'prerelease': false,
        'assets': [
          {'state': 'uploaded', ...spec},
        ],
      });
      expect(
        LinuxBuild.latest(
          project,
          [
            release({...hosted, 'size': 5}),
            release({...hosted, 'id': 1}),
            release({...hosted, 'digest': next['digest']}),
            release({...hosted, 'state': 'new'}),
            release(hosted)..json['target_commitish'] = 'f' * 40,
            release(next),
          ],
          false,
          cache,
        )!.version,
        '1.0.0',
      );
      final update = LinuxBuild.latest(
        project,
        [release(hosted)],
        false,
        cache,
      )!;
      expect(update.version, '1.6.0');
      expect(update.assetId, hosted['id']);
      expect(update.sha, hosted['sha']);
      expect(update.digest, hosted['digest']);
      final other = release(hosted)..json['tag_name'] = 'other-game-1.6.0';
      expect(
        LinuxBuild.latest(project, [other], false, cache)!.version,
        '1.0.0',
      );
      final downloads = await Directory('${cache.path}/Downloads').create();
      LinuxBuild? select() =>
          LinuxBuild.latest(project, [], false, cache, downloads: downloads);
      final saved = File('${downloads.path}/${next['name']}');
      await saved.writeAsString('partial');
      expect(select()!.version, '1.0.0');
      final handle = await saved.open(mode: FileMode.write);
      await handle.truncate(next['size'] as int);
      await handle.close();
      expect(select()!.version, '1.3.0');
      expect(select()!.digest, next['digest']);
      expect(select()!.sha, isNull);
      final stale = release(hosted)..json['tag_name'] = 'odd-shift-1.5.0';
      LinuxBuild? fromReleases(List<Release> releases) => LinuxBuild.latest(
        project,
        releases,
        false,
        cache,
        downloads: downloads,
      );
      expect(fromReleases([stale])!.local!.path, saved.path);
      final newer = fromReleases([stale, release(hosted)])!;
      expect(newer.version, '1.6.0');
      expect(newer.assetId, hosted['id']);
      expect(newer.local, isNull);
      await saved.rename('${saved.path}.other');
      await Link(saved.path).create('${saved.path}.other');
      expect(select()!.version, '1.0.0');
      await File('${cache.path}/${next['name']}').create();
      expect(LinuxBuild.latest(project, [], false, cache)!.version, '1.3.0');
      // Stable seeds must never be staged for a Development install.
      expect(LinuxBuild.latest(project, [], true, cache)!.local, isNull);
    },
  );

  test(
    'Odd Shift preview is explicit, pinned, and independent of Stable releases',
    () async {
      final catalog =
          jsonDecode(await File('assets/catalog.json').readAsString()) as List;
      final row = catalog.singleWhere((p) => p['id'] == 'odd-shift');
      final project = Project.fromJson(row);
      expect(LinuxBuild.latest(project, [], false, cache), isNull);
      final preview = LinuxBuild.latest(
        project,
        [
          Release({
            'tag_name': 'v9.0.0-dev.9',
            'prerelease': true,
            'assets': [],
          }),
        ],
        true,
        cache,
      )!;
      expect(preview.dev, isTrue);
      expect(preview.version, '1.7.0-dev.1');
      expect(preview.assetId, 968985717);
      expect(preview.sha, '78d5753e0523ad93d5e36a8348328c41436e5bd0');
      expect(preview.size, 37727135);
      expect(
        preview.digest,
        'sha256:f28aad50921a057f76fd0162763bfe0d2d98b788467fc1fba542539fd25b1a3a',
      );
      expect(
        preview.publicDownload.toString(),
        'https://github.com/khonager/core/releases/download/odd-shift-1.7.0-dev.1/OddShift-1.7.0-dev.1-Linux-x86_64.tar.gz',
      );
      for (final change in [
        {'repository': 'owner/other'},
        {'id': 'another-game'},
        for (final spec in [
          {'private': true},
          {'executable': 'other'},
          {'asset': 'OddShift-{version}-Linux-arm64.tar.gz'},
          {
            'files': ['Other.pck'],
          },
          {'schema': 2},
        ])
          {
            'linuxX64': {...project.linuxX64!, ...spec},
          },
      ]) {
        final other = Project.fromJson({
          ...row as Map<String, dynamic>,
          ...change,
        });
        expect(LinuxBuild.latest(other, [], true, cache), isNull);
      }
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

  final pin = {
    'tag': 'native-v0.1.0',
    'name': 'Party-Linux-x86_64.zip',
    'size': data.length,
    'digest': hash,
    'id': 84,
    'sha': 'b' * 40,
  };
  final native = Project(
    id: game.id,
    name: game.name,
    description: game.description,
    repository: game.repository,
    linuxX64: {...game.linuxX64!, 'nativeZip': pin},
  );
  Release zip({
    String tag = 'native-v0.1.0',
    bool dev = true,
    String target = 'unstable',
    Map<String, dynamic> change = const {},
  }) => Release({
    'tag_name': tag,
    'prerelease': dev,
    'target_commitish': target,
    'assets': [
      {
        'name': pin['name'],
        'id': pin['id'],
        'digest': hash,
        'size': data.length,
        'state': 'uploaded',
        ...change,
      },
    ],
  });

  test(
    'native ZIP requires an exact development release and immutable pin',
    () {
      LinuxBuild? select(Release r) =>
          LinuxBuild.latest(native, [r], true, cache);
      final found = select(zip())!;
      expect(found.version, '0.1.0');
      expect(found.dev, isTrue);
      expect(found.assetId, 84);
      expect(found.sha, pin['sha']);
      expect(
        LinuxBuild.latest(native, [zip(dev: false)], false, cache),
        isNull,
      );
      expect(LinuxBuild.latest(game, [zip()], true, cache), isNull);
      expect(select(zip(dev: false)), isNull);
      for (final change in <Map<String, dynamic>>[
        {'id': 85},
        {'digest': 'sha256:${'f' * 64}'},
        {'size': 6},
        {'state': 'new'},
        {'name': 'Party-Windows-x86_64.zip'},
      ]) {
        expect(select(zip(change: change)), isNull);
      }
      final duplicate = zip();
      final assets = duplicate.json['assets'] as List;
      assets.add(assets.first);
      expect(select(duplicate), isNull);
    },
  );

  test(
    'private native ZIP stays local and yields to newer hosted releases',
    () async {
      final localBytes = data.reversed.toList();
      final localDigest = 'sha256:${sha256.convert(localBytes)}';
      final project = Project(
        id: game.id,
        name: game.name,
        description: game.description,
        repository: game.repository,
        linuxX64: {
          ...game.linuxX64!,
          'nativeZip': {...pin, 'localDigest': localDigest},
        },
      );
      LinuxBuild? choose(List<Release> releases) =>
          LinuxBuild.latest(project, releases, true, cache);
      final file = File('${cache.path}/${pin['name']}');
      expect(choose([]), isNull);
      expect(choose([zip()])!.digest, hash);
      await file.writeAsBytes([0]);
      expect(choose([]), isNull);
      await file.writeAsBytes(localBytes);
      expect(LinuxBuild.latest(project, [], false, cache), isNull);
      expect(LinuxBuild.latest(native, [], true, cache), isNull);
      final local = choose([zip()])!;
      expect(local.local!.path, file.path);
      expect(local.version, '0.1.0');
      expect(local.dev, isTrue);
      expect(local.sha, isNull);
      expect(local.assetId, isNull);
      expect(local.digest, localDigest);
      final newer = choose([
        zip(tag: 'native-v0.1.1', change: {'id': 101}),
      ])!;
      expect(newer.assetId, 101);
      expect(newer.local, isNull);
      expect(newer.digest, hash);
      await file.rename('${file.path}.real');
      await Link(file.path).create('${file.path}.real');
      expect(choose([]), isNull);
      expect(
        choose([
          zip(change: {'digest': localDigest}),
        ]),
        isNull,
      );
    },
  );

  test(
    'native ZIP upgrades use canonical newer tags and validated GitHub assets',
    () {
      LinuxBuild? choose(List<Release> releases) =>
          LinuxBuild.latest(native, releases, true, cache);
      for (final tag in [
        'native-v0.0.9',
        'native-v0.01.0',
        'native-v1.0.0-rc.1',
        'v1.0.0',
        'dev',
      ]) {
        expect(
          choose([
            zip(tag: tag, change: {'id': 90}),
          ]),
          isNull,
        );
      }
      for (final change in <Map<String, dynamic>>[
        {'id': 0},
        {'id': '45'},
        {'digest': 'sha256:abc'},
        {'size': 0},
        {'size': 536870913},
        {'state': null},
        {'name': 'Party-Linux-x86_64.zip.sh'},
      ]) {
        expect(choose([zip(tag: 'native-v0.2.0', change: change)]), isNull);
      }
      final newer = zip(tag: 'native-v0.10.0', change: {'id': 101});
      final prior = zip(
        tag: 'native-v0.2.0',
        target: 'a' * 40,
        change: {'id': 90},
      );
      expect(choose([prior])!.sha, 'a' * 40);
      final latest = choose([newer, prior, zip()])!;
      expect(latest.version, '0.10.0');
      expect(latest.assetId, 101);
      expect(latest.sha, isNull);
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
