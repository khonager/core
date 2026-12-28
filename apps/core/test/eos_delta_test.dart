import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:core_app/data/github.dart';
import 'package:core_app/data/library.dart';
import 'package:core_app/data/linux_download.dart';
import 'package:core_app/data/linux_game.dart';
import 'package:core_app/domain/project.dart';
import 'package:core_app/platform/device.dart';
import 'package:core_app/platform/linux_archive.dart';
import 'package:core_app/platform/linux_store.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

String hash(List<int> data) => 'sha256:${sha256.convert(data)}';
final old = utf8.encode('GDPCbefore');
final next = utf8.encode('GDPCafter');
List<int> n(int value) =>
    (ByteData(8)..setInt64(0, value, Endian.little)).buffer.asUint8List();
List<int> stream() => [
  ...ascii.encode('COREDEL1'),
  ...n(old.length),
  ...n(next.length),
  ...sha256.convert(old).bytes,
  ...sha256.convert(next).bytes,
  2,
  0,
  0,
  0,
  0,
  ...n(0),
  ...n(4),
  1,
  ...n(5),
  ...utf8.encode('after'),
];

void main() {
  late Directory tmp;
  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('core-delta-');
  });
  tearDown(() => tmp.delete(recursive: true));
  test('bounded copy, literal, invalid inputs and cancellation', () async {
    final base = File('${tmp.path}/base')..writeAsBytesSync(old);
    var i = 0;
    Future<File> decode(
      List<int> bytes, {
      bool stop = false,
      String? target,
    }) async {
      final output = File('${tmp.path}/out-${i++}');
      await reconstructPack(
        base: base,
        patch: File('${tmp.path}/patch')..writeAsBytesSync(gzip.encode(bytes)),
        output: output,
        baseSize: old.length,
        targetSize: next.length,
        baseDigest: hash(old),
        targetDigest: target ?? hash(next),
        cancelled: () => stop,
      );
      return output;
    }

    expect(await (await decode(stream())).readAsBytes(), next);
    for (final bad in [
      stream()..removeLast(),
      stream()..add(0),
      stream()..[0] = 0,
      stream()..[24] = 0,
      stream()..[92] = 9,
      stream()..[93] = 255,
      stream()..[100] = 255,
      stream()..[101] = 0,
      stream()..[110] = 255,
      stream()..[91] = 1,
      stream()..last = 0,
    ]) {
      await expectLater(decode(bad), throwsFormatException);
    }
    await expectLater(
      decode(stream(), target: hash(old)),
      throwsFormatException,
    );
    await expectLater(decode(stream(), stop: true), throwsStateError);
    final real = base.renameSync('${tmp.path}/original');
    Link(base.path).createSync(real.path);
    await expectLater(decode(stream()), throwsFormatException);
    Link(base.path).deleteSync();
    base.writeAsBytesSync(old.reversed.toList());
    await expectLater(decode(stream()), throwsFormatException);
  });

  if (!LinuxStore.supported) return;
  for (final mode in [
    'valid',
    'credits',
    'alternative',
    'alternative wrong base',
    'alternative wrong target',
    'credits audio',
    'credits both',
    'credits old digest',
    'credits target digest',
    'credits path',
    'credits runner',
    'credits duplicate',
    'credits overlapping',
    'credits oversized',
    'credits invalid text',
    'credits asset',
    'credits cancel',
    'corrupt',
    'missing',
    'unsafe',
    'wrong base',
    'cancel',
  ]) {
    test('EOS installer: $mode', () async {
      final p = Project.fromJson(
        (jsonDecode(File('assets/catalog.json').readAsStringSync()) as List)
            .singleWhere((p) => p['id'] == 'elemental'),
      );
      final store = LinuxStore(dataHome: tmp.path);
      const from = 'Elemental-Crossing-v0.22-Linux',
          to = 'Elemental-Crossing-v0.23-Linux';
      const notes = 'ELEMENTAL-LAB.md', pack = 'elemental.pck';
      final alt = mode.startsWith('alternative');
      const other = 'Elemental-Crossing-v0.22-to-v0.23.delta.json';
      final changing = mode.startsWith('credits');
      final cancelling = mode.endsWith('cancel');
      const audio = 'Audio-Credits.txt';
      const audioAsset = 'Elemental-Crossing-v0.23-Audio-Credits.txt';
      final both = mode == 'credits both';
      final credits = mode == 'credits audio' ? audio : 'Asset Credits.txt';
      final asset = mode == 'credits audio'
          ? audioAsset
          : 'Elemental-Crossing-v0.23-Asset-Credits.txt';
      final updated = utf8.encode('Additional CC0 credit');
      final runner = File('/usr/bin/true').readAsBytesSync();
      final files = {
        for (final name in EosDelta.kept)
          name: name == 'elemental' ? runner : utf8.encode(name),
      };
      Map spec(String path, List<int> data) => {
        'path': path,
        'size': data.length,
        'digest': hash(data),
      };
      Future<File> archive(String folder, List<int> data) async {
        final dir = Directory('${tmp.path}/$folder')..createSync();
        for (final e in {
          ...files,
          if (changing && folder == to) credits: updated,
          if (both && folder == to) audio: updated,
          notes: utf8.encode(folder),
          pack: data,
        }.entries) {
          File('${dir.path}/${e.key}').writeAsBytesSync(e.value);
        }
        final path = '${dir.path}.tar.gz';
        expect(
          (await Process.run('tar', [
            '-czf',
            path,
            '-C',
            tmp.path,
            folder,
          ])).exitCode,
          0,
        );
        return File(path);
      }

      final base = await archive(from, old);
      final full = (await archive(to, next)).readAsBytesSync();
      final digest = hash(base.readAsBytesSync());
      await store.install(
        id: p.id,
        name: p.name,
        executable: '$from/elemental',
        requiredFiles: ['$from/$pack', '$from/LICENSE'],
        archive: base,
        digest: digest,
        size: base.lengthSync(),
        version: '0.22.0',
        dev: true,
        sha: null,
        cancelled: () => false,
      );
      final root = '${tmp.path}/khonager-core/games/elemental/current';
      final before = Link(root).targetSync();
      final readme = utf8.encode(to);
      final patch = gzip.encode(stream());
      const tag = 'elemental-0.23.0-dev.1',
          delta = 'Elemental-Crossing-v0.22-to-v0.23.coredelta',
          doc = 'Elemental-Crossing-v0.23-LAB.md',
          meta = 'Elemental-Crossing-v0.23.delta.json';
      final replacement = {
        'base': spec(
          credits,
          mode == 'credits old digest' ? old : files[credits]!,
        ),
        'target': {
          ...spec(
            mode == 'credits path'
                ? '../escape'
                : mode == 'credits runner'
                ? 'elemental'
                : credits,
            mode == 'credits target digest'
                ? next
                : mode == 'credits invalid text'
                ? [255]
                : updated,
          ),
          'asset': mode == 'credits asset' ? 'other.txt' : asset,
        },
      };
      final manifest = utf8.encode(
        jsonEncode({
          'schema': 'core-delta-1',
          'format': 'COREDEL1+gzip',
          'game': p.name,
          'base_tag': 'elemental-0.22.0-dev.1',
          'base_version': '0.22.0',
          'target_tag': tag,
          'target_version': '0.23.0',
          'patch': {...spec('', patch), 'asset': delta},
          'readme': {...spec(notes, readme), 'asset': doc},
          'base_pck': spec(pack, mode == 'wrong base' ? next : old),
          'target_pck': spec(mode == 'unsafe' ? '../escape' : pack, next),
          'platforms': {
            'linux': {
              if (alt) ...{
                'base_archive': {
                  ...spec('$from.tar.gz', base.readAsBytesSync()),
                  'digest': mode == 'alternative wrong base'
                      ? hash(next)
                      : digest,
                },
                'target_archive': spec(
                  '$to.tar.gz',
                  mode == 'alternative wrong target' ? old : full,
                ),
              },
              'base_readme': spec(notes, utf8.encode(from)),
              if (changing)
                'replacements': [
                  replacement,
                  if (both)
                    {
                      'base': spec(audio, files[audio]!),
                      'target': {...spec(audio, updated), 'asset': audioAsset},
                    },
                  if (mode == 'credits duplicate') replacement,
                ],
              'unchanged': [
                for (final e in files.entries)
                  if (!changing ||
                      (e.key != credits && (!both || e.key != audio)) ||
                      mode == 'credits overlapping')
                    spec(e.key, e.value),
                spec('launch.sh', [1]),
              ],
            },
          },
        }),
      );
      final assets = {
        if (alt) other: manifest,
        meta: manifest,
        if (changing)
          asset: mode == 'credits oversized'
              ? List<int>.filled(262145, 1)
              : mode == 'credits invalid text'
              ? [255]
              : updated,
        if (both) audioAsset: updated,
        doc: readme,
        if (mode != 'missing') delta: patch,
        '$to.tar.gz': full,
      };
      var index = 0;
      final release = Release({
        'tag_name': tag,
        'draft': false,
        'prerelease': true,
        'target_commitish': 'a' * 40,
        'html_url': '${p.githubUrl}/releases/tag/$tag',
        'assets': [
          for (final e in assets.entries)
            {
              'name': e.key,
              'size': e.value.length,
              'digest': hash(e.value),
              'id': ++index,
              'url':
                  'https://api.github.com/repos/khonager/core/releases/assets/$index',
              'state': 'uploaded',
              'browser_download_url':
                  '${p.githubUrl}/releases/download/$tag/${e.key}',
            },
        ],
      }, deltaDigest: hash(manifest));
      final requests = <String>[];
      SharedPreferences.setMockInitialValues({});
      final lib = Library(
        preferences: await SharedPreferences.getInstance(),
        device: Device(),
        github: GitHub(
          client: MockClient((r) async {
            final name = r.url.pathSegments.last;
            requests.add(name);
            expect(Link(root).targetSync(), before);
            return http.Response.bytes(
              mode == 'corrupt' && name == delta
                  ? List.filled(patch.length, 0)
                  : assets[name]!,
              200,
            );
          }),
        ),
      );
      addTearDown(lib.dispose);
      final game =
          LinuxGame(lib, p, store: store, cache: Directory('${tmp.path}/cache'))
            ..dev = true
            ..installed = await store.installed(p.id)
            ..offer = LinuxBuild.latest(p, [release], true, tmp);
      if (alt) {
        game.offer = LinuxBuild(
          version: '0.23.0',
          dev: true,
          digest: hash(full),
          size: full.length,
          assetId: index,
          publicDownload: Uri.parse(
            '${p.githubUrl}/releases/download/$tag/$to.tar.gz',
          ),
          runnerDigest: hash(runner),
          preview: release,
        );
      }
      addTearDown(game.dispose);
      if (cancelling) {
        game.addListener(() {
          if (game.action == GameAction.installing) game.cancel();
        });
      }
      expect(game.offer?.digest, hash(full));
      final reviewed = game.offer!;
      final offeredPatch = game.deltaBytes != null;
      if (offeredPatch) {
        await game.install();
        expect(requests, isNot(contains('$to.tar.gz')));
      }
      if (!cancelling && game.installed?['version'] == '0.22.0') {
        // This test injects its own release instead of a catalog refresh.
        game.offer = reviewed;
        expect(game.deltaFailed, offeredPatch);
        expect(game.fullReason, isNotNull);
        expect(Link(root).targetSync(), before);
        await game.installFull();
      }
      if (alt) {
        expect(requests.first, other);
        expect(requests, isNot(contains(meta)));
      }
      expect(
        requests.contains('$to.tar.gz'),
        mode != 'valid' &&
            mode != 'alternative' &&
            mode != 'credits' &&
            mode != 'credits audio' &&
            !both &&
            !cancelling,
      );
      expect(
        game.installed?['version'],
        cancelling ? '0.22.0' : '0.23.0',
        reason: game.problem,
      );
      expect(Link(root).targetSync() == before, cancelling);
      expect(File('$root/files/escape').existsSync(), isFalse);
      if (!cancelling) {
        expect(File('$root/files/$to/$pack').readAsBytesSync(), next);
        if (changing) {
          final notesFile = File('$root/files/$to/$credits');
          expect(notesFile.readAsBytesSync(), updated);
          if (both) {
            expect(File('$root/files/$to/$audio').readAsBytesSync(), updated);
          }
          expect(notesFile.statSync().mode & 0x49, 0);
        }
        expect(await store.launch(p.id, '$to/elemental'), 0);
      }
    });
  }
}
