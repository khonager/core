import 'dart:convert';
import 'dart:io';

import 'package:core_app/platform/linux_archive.dart';
import 'package:core_app/platform/linux_store.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  if (!LinuxStore.supported) return;

  const id = 'elemental';
  const old = 'Elemental-Crossing-v0.40-Linux';
  const next = 'Elemental-Crossing-v0.41-Linux';
  const pack = 'elemental.pck';
  late Directory temp;
  late LinuxStore store;
  late String root, original, runner;
  late File damaged, save;
  late Link current;
  late ({String version, String digest}) approved;

  Future<String> hash(File f) async =>
      'sha256:${await sha256.bind(f.openRead()).single}';

  Future<void> install({
    bool first = false,
    bool repair = true,
    bool dev = true,
    String? expected,
    String? digest,
    String? version,
    bool Function()? cancel,
  }) async {
    final folder = first ? old : next;
    final file = File('${temp.path}/$folder.tar.gz');
    await store.install(
      id: id,
      name: 'Element of Survival',
      executable: '$folder/elemental',
      requiredFiles: ['$folder/$pack', '$folder/LICENSE'],
      archive: file,
      digest: digest ?? await hash(file),
      size: await file.length(),
      runnerDigest: runner,
      expectedBaseDigest: first ? null : expected ?? approved.digest,
      expectedDevelopment: first ? null : approved,
      version: version ?? (first ? '0.40.0' : '0.41.0'),
      dev: dev,
      sha: 'a' * 40,
      cancelled: cancel ?? () => false,
      repairDevelopment: !first && repair,
    );
  }

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('core-eos-repair-');
    addTearDown(() => temp.delete(recursive: true));
    store = LinuxStore(dataHome: temp.path);
    root = '${temp.path}/khonager-core/games/$id';
    current = Link('$root/current');
    for (final folder in [old, next]) {
      final path = '${temp.path}/$folder';
      await Directory(path).create();
      for (final name in {...EosDelta.kept, 'ELEMENTAL-LAB.md', pack}) {
        if (name == 'elemental') {
          runner = await hash(await File('/usr/bin/true').copy('$path/$name'));
        } else {
          await File('$path/$name').writeAsString('GDPC$folder/$name');
        }
      }
      final tar = await Process.run('tar', [
        '--format=ustar',
        '-czf',
        '$path.tar.gz',
        '-C',
        temp.path,
        folder,
      ]);
      expect(tar.exitCode, 0, reason: tar.stderr.toString());
    }
    await install(first: true);
    original = await current.target();
    final receipt = (await store.installed(id))!;
    approved = (version: '0.40.0', digest: receipt['digest'] as String);
    damaged = File('$root/$original/files/$old/$pack');
    save = File('$root/$original/files/$old/progress.save');
    await save.writeAsString('retained');
    await damaged.writeAsString('GDPCdamaged');
  });

  test(
    'only explicit full repair replaces damaged pack and keeps old tree',
    () async {
      await expectLater(store.installed(id), throwsStateError);
      await expectLater(install(repair: false), throwsStateError);
      expect(await current.target(), original);
      await install();
      expect(await current.target(), isNot(original));
      expect((await store.installed(id))!['version'], '0.41.0');
      expect(await store.launch(id, '$next/elemental'), 0);
      expect(
        await File('$root/current/files/$next/$pack').readAsString(),
        'GDPC$next/$pack',
      );
      expect(await save.readAsString(), 'retained');
      expect(await damaged.readAsString(), 'GDPCdamaged');
      expect(await File('$root/$original/receipt.json').exists(), isTrue);
      expect(
        await File('$root/$original/files/$old/elemental').exists(),
        isTrue,
      );
    },
  );

  test(
    'repair rejects stale approval, wrong channel, downgrade and bad archive',
    () async {
      await expectLater(
        install(expected: 'sha256:${'1' * 64}'),
        throwsStateError,
      );
      await expectLater(install(dev: false), throwsStateError);
      await expectLater(install(version: '0.39.0'), throwsStateError);
      await expectLater(
        install(digest: 'sha256:${'0' * 64}'),
        throwsFormatException,
      );
      final record = File('$root/$original/receipt.json');
      final receipt = jsonDecode(await record.readAsString()) as Map;
      receipt['digest'] = 'sha256:${'2' * 64}';
      await record.writeAsString(jsonEncode(receipt));
      await expectLater(install(), throwsStateError);
      expect(await current.target(), original);
      expect(await save.readAsString(), 'retained');
    },
  );

  test('repair refuses a redirected pack or a second modified file', () async {
    await damaged.delete();
    final link = await Link(damaged.path).create(save.path);
    await expectLater(install(), throwsStateError);
    await link.delete();
    await damaged.writeAsString('GDPCdamaged');
    await File('$root/$original/files/$old/LICENSE').writeAsString('changed');
    await expectLater(install(), throwsStateError);
    expect(await current.target(), original);
    expect(await save.readAsString(), 'retained');
  });

  List<FileSystemEntity> releases() =>
      Directory(root).listSync(followLinks: false);

  test('repair detects a changed receipt during extraction', () async {
    var changed = false;
    await expectLater(
      install(
        cancel: () {
          if (!changed && releases().whereType<Directory>().length == 2) {
            final record = File('$root/$original/receipt.json');
            final receipt = jsonDecode(record.readAsStringSync()) as Map;
            receipt['sha'] = 'b' * 40;
            record.writeAsStringSync(jsonEncode(receipt));
            changed = true;
          }
          return false;
        },
      ),
      throwsStateError,
    );
    expect(changed, isTrue);
    expect(await current.target(), original);
    expect(releases().whereType<Directory>(), hasLength(1));
    expect(await save.readAsString(), 'retained');
  });

  test('cancellation at the staged switch leaves original active', () async {
    await expectLater(
      install(cancel: () => releases().whereType<Link>().length > 1),
      throwsStateError,
    );
    expect(await current.target(), original);
    expect(releases().whereType<Directory>(), hasLength(1));
    expect(await save.readAsString(), 'retained');
  });
}
