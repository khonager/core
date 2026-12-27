import 'dart:convert';
import 'dart:io';
import 'package:core_app/data/lan_target.dart';
import 'package:core_app/platform/catalog_link.dart'
    show Permission, Item, Receipt;
import 'package:core_app/data/github.dart';
import 'package:core_app/data/library.dart';
import 'package:core_app/data/linux_game.dart';
import 'package:core_app/domain/project.dart';
import 'package:core_app/platform/device.dart';
import 'package:core_app/platform/linux_store.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

String digest(List<int> data) => 'sha256:${sha256.convert(data)}';
void main() {
  if (!LinuxStore.supported) return;
  for (final mode in [
    'multiple',
    'wrong base',
    'wrong pin',
    'wrong path',
    'missing patch',
    'runner',
    'wrong target',
  ]) {
    test('Catalog opt-in through the Linux game installer: $mode', () async {
      final tmp = await Directory.systemTemp.createTemp('core-files-test');
      addTearDown(() => tmp.delete(recursive: true));
      final data =
          (jsonDecode(File('assets/catalog.json').readAsStringSync()) as List)
              .singleWhere((x) => x['id'] == 'shadow-strike-arena');
      final spec = data['linuxX64'];
      final pin = spec['publicRevision'];
      final String folder = spec['executable'].split('/').first;
      final String runner = spec['executable'];
      final String pack = spec['files'][0];
      const prior = '0.4.1+fx.1', next = '0.5.0';
      final String tag = pin['tag'];
      final side = Directory('${tmp.path}/patches');
      Future<File> archive(String version) async {
        final file = File('${tmp.path}/$version.tar.gz');
        Directory('${tmp.path}/$folder').createSync();
        File('/usr/bin/true').copySync('${tmp.path}/$runner');
        File('${tmp.path}/$pack').writeAsBytesSync([
          ...utf8.encode('GDPC$version'),
          ...List.filled(40000, 65),
        ]);
        File('${tmp.path}/$folder/notes.md').writeAsStringSync(version);
        expect(
          (await Process.run('tar', [
            '-czf',
            file.path,
            '-C',
            tmp.path,
            folder,
          ])).exitCode,
          0,
        );
        return file;
      }

      final base = await archive(prior), full = await archive(next);
      final generated = await Process.run('python3', [
        '../../scripts/build_linux_delta.py',
        data['id'],
        prior,
        next,
        tag,
        base.path,
        full.path,
        side.path,
      ]);
      expect(generated.exitCode, 0, reason: generated.stderr.toString());
      final meta = File('${side.path}/${data['id']}.delta.json');
      final manifest = jsonDecode(meta.readAsStringSync());
      final rows = manifest['files'] as List;
      final first = rows.firstWhere((r) => r.containsKey('patch'));
      if (mode == 'wrong base') {
        manifest['base']['digest'] = 'sha256:${'0' * 64}';
      }
      if (mode == 'wrong target') {
        first['target']['digest'] = 'sha256:${'0' * 64}';
      }
      if (mode == 'wrong path') first['path'] = '../outside';
      if (mode == 'runner') first['path'] = runner;
      if (mode != 'multiple') meta.writeAsStringSync(jsonEncode(manifest));
      final hash = digest(base.readAsBytesSync());
      pin['digest'] = digest(full.readAsBytesSync());
      pin['size'] = full.lengthSync();
      pin['deltaDigest'] = mode == 'wrong pin'
          ? 'sha256:${'0' * 64}'
          : digest(meta.readAsBytesSync());
      final project = Project.fromJson(data);
      final store = LinuxStore(dataHome: tmp.path);
      await store.install(
        id: project.id,
        name: project.name,
        executable: runner,
        requiredFiles: [pack],
        archive: base,
        digest: hash,
        size: base.lengthSync(),
        version: prior,
        dev: true,
        sha: null,
        cancelled: () => false,
      );
      final files = {
        for (final file in side.listSync().whereType<File>())
          file.uri.pathSegments.last: file,
      };
      final assets = <Map>[
        {...pin, 'state': 'uploaded'},
      ];
      const repo = 'https://github.com/khonager/core';
      for (final entry in files.entries) {
        final id = assets.length;
        if (mode == 'missing patch' && entry.key.endsWith('.coredelta')) {
          continue;
        }
        assets.add({
          'name': entry.key,
          'id': id,
          'state': 'uploaded',
          'size': entry.value.lengthSync(),
          'digest': digest(entry.value.readAsBytesSync()),
          'url':
              'https://api.github.com/repos/khonager/core/releases/assets/$id',
          'browser_download_url': '$repo/releases/download/$tag/${entry.key}',
        });
      }
      final row = {
        'tag_name': tag,
        'target_commitish': pin['sha'],
        'html_url': '$repo/releases/tag/$tag',
        'draft': false,
        'prerelease': true,
        'assets': assets,
      };
      int bytes = 0, archives = 0;
      SharedPreferences.setMockInitialValues({});
      final lib = Library(
        preferences: await SharedPreferences.getInstance(),
        device: Device(),
        github: GitHub(
          client: MockClient((r) async {
            expect(r.headers['Authorization'], isNull);
            if (r.url.path.endsWith('/releases/tags/$tag')) {
              return http.Response(jsonEncode(row), 200);
            }
            if (r.url.path.endsWith('/assets/${pin['id']}')) {
              archives++;
              expect((await store.installed(project.id))!['version'], prior);
              return http.Response.bytes(full.readAsBytesSync(), 200);
            }
            final file = files[r.url.pathSegments.last]!;
            bytes += file.lengthSync();
            return http.Response.bytes(file.readAsBytesSync(), 200);
          }),
        ),
      );
      addTearDown(lib.dispose);
      final game = LinuxGame(
        lib,
        project,
        store: store,
        cache: Directory('${tmp.path}/cache'),
      )..dev = true;
      addTearDown(game.dispose);
      await game.refresh();
      expect(game.canInstall, true);
      if (mode == 'multiple') {
        final target = deckTarget(
          game,
          (who, action, item, version) async => true,
        );
        final snapshot = await target.inspect(Item.shadow);
        expect(snapshot.installed, prior);
        expect(snapshot.upgrade, next);
        expect(
          await target.execute(
            Permission.update,
            Item.shadow,
            snapshot,
            () async => true,
          ),
          Receipt.queued,
        );
        for (var i = 0; game.locked && i < 500; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        expect(game.locked, false);
      } else {
        await game.install();
      }
      expect(game.installed?['version'], next, reason: game.problem);
      expect(archives, mode == 'multiple' ? 0 : 1);
      if (mode == 'multiple') {
        expect(bytes, lessThan(full.lengthSync()));
        expect(rows.where((r) => r.containsKey('patch')), hasLength(2));
      }
      final root =
          '${tmp.path}/khonager-core/games/${project.id}/current/files';
      for (final path in [runner, pack, '$folder/notes.md']) {
        expect(
          digest(File('$root/$path').readAsBytesSync()),
          digest(File('${tmp.path}/$path').readAsBytesSync()),
        );
      }
      expect(game.canInstall, false);
    }, timeout: const Timeout(Duration(minutes: 3)));
  }
}
