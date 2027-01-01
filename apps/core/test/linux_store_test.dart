import 'dart:io';
import 'dart:convert';
import 'dart:typed_data';
import 'package:core_app/domain/project.dart';
import 'package:core_app/platform/steam_library.dart';
import 'package:core_app/platform/steam_shortcuts.dart';

import 'package:core_app/platform/linux_store.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  if (!LinuxStore.supported) return;

  late Directory tmp;
  late LinuxStore store;
  late Directory game;
  late String home;
  late String root;
  late File desktop;
  const id = 'demo';
  const binary = 'Demo/game.x86_64';
  const pack = 'Demo/game.pck';

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('core-linux-');
    home = "${tmp.path}/Joe's Games";
    root = '$home/khonager-core/games/$id';
    desktop = File('$home/applications/khonager-core-$id.desktop');
    store = LinuxStore(dataHome: home);
    game = await Directory('${tmp.path}/Demo').create();
    await File('/usr/bin/true').copy('${tmp.path}/$binary');
    await File('${tmp.path}/$pack').writeAsString('GDPCdemo');
    await File('${game.path}/play.sh').writeAsString('exit 99');
  });

  tearDown(() => tmp.delete(recursive: true));

  Future<File> archive({List<String> paths = const ['Demo']}) async {
    final file = File('${tmp.path}/asset.tar.gz');
    final result = await Process.run('tar', [
      '-czf',
      file.path,
      '-C',
      tmp.path,
      ...paths,
    ]);
    expect(result.exitCode, 0, reason: result.stderr.toString());
    return file;
  }

  Future<void> install({
    String version = '1.0',
    String? digest,
    String? runnerDigest,
    File? file,
    bool Function()? cancelled,
    String executable = binary,
    String name = 'Demo Game',
    bool empty = false,
    ({String version, String digest})? expected,
  }) async {
    final download = file ?? await archive();
    await store.install(
      requireEmpty: empty,
      runnerDigest: runnerDigest,
      expectedDevelopment: expected,
      id: id,
      name: name,
      executable: executable,
      requiredFiles: [pack],
      archive: download,
      digest:
          digest ?? 'sha256:${await sha256.bind(download.openRead()).single}',
      size: await download.length(),
      version: version,
      dev: version == '2.0',
      sha: 'a' * 40,
      cancelled: cancelled ?? () => false,
    );
  }

  test('catalog runner mismatch preserves the verified installation', () async {
    await install();
    final before = Link('$root/current').targetSync();
    final old = desktop.readAsBytesSync();
    await expectLater(
      install(version: '2.0', runnerDigest: 'sha256:${'a' * 64}'),
      throwsFormatException,
    );
    expect(Link('$root/current').targetSync(), before);
    expect(desktop.readAsBytesSync(), old);
    expect((await store.installed(id))!['version'], '1.0');
    final hash = await sha256.bind(File('/usr/bin/true').openRead()).single;
    await install(version: '2.0', runnerDigest: 'sha256:$hash');
    expect((await store.installed(id))!['version'], '2.0');
  });

  const steamProject = Project(
    id: id,
    name: 'Demo Game',
    description: '',
    repository: 'example/demo',
    linuxX64: {'executable': binary},
  );
  Future<File> shortcuts(String account) async {
    final config = Directory(
      '${tmp.path}/.local/share/Steam/userdata/$account/config',
    );
    await config.create(recursive: true);
    return File('${config.path}/shortcuts.vdf');
  }

  test(
    'Steam receives one verified shortcut across updates and other accounts stay untouched',
    () async {
      await install();
      final primary = await shortcuts('123'), other = await shortcuts('456');
      await other.writeAsString('untouched');
      final existing = SteamShortcuts.append(SteamShortcuts.empty, [
        (name: 'Separate', launcher: '/tmp/Separate/current/launch'),
      ]).data;
      await primary.writeAsBytes(existing);
      final pending = SteamLibrary(
        home: tmp.path,
        store: store,
        busy: () => true,
      );
      expect(await pending.sync('123', [steamProject]), SteamLibrary.deferred);
      expect(primary.readAsBytesSync(), existing);
      final service = SteamLibrary(
        home: tmp.path,
        store: store,
        busy: () => false,
      );
      expect(service.accounts(), ['123', '456']);
      expect(await service.sync('123', [steamProject]), startsWith('Added 1'));
      final updated = primary.readAsBytesSync();
      expect(
        updated.take(existing.length - 2),
        existing.take(existing.length - 2),
      );
      expect(latin1.decode(updated), contains('"$root/current/launch"'));
      final backup = primary.parent
          .listSync(recursive: true)
          .whereType<File>()
          .singleWhere((f) => f.path.endsWith('.original'));
      expect(backup.readAsBytesSync(), existing);
      await install(version: '2.0');
      expect(await service.sync('123', [steamProject]), contains('already'));
      expect(primary.readAsBytesSync(), updated);
      expect(other.readAsStringSync(), 'untouched');
      expect((await Process.run('$root/current/launch', [])).exitCode, 0);
    },
  );
  test(
    'Steam refuses a redirected account, changed launcher and malformed files',
    () async {
      await install();
      final primary = await shortcuts('123');
      final service = SteamLibrary(
        home: tmp.path,
        store: store,
        busy: () => false,
      );
      expect(
        await service.sync('../123', [steamProject]),
        startsWith('Select'),
      );
      await primary.writeAsString('malformed');
      await expectLater(
        service.sync('123', [steamProject]),
        throwsFormatException,
      );
      expect(primary.readAsStringSync(), 'malformed');
      await primary.delete();
      final outside = await shortcuts('234');
      await outside.writeAsBytes(SteamShortcuts.empty);
      await Link(primary.path).create(outside.path);
      await expectLater(service.sync('123', [steamProject]), throwsStateError);
      expect(outside.readAsBytesSync(), SteamShortcuts.empty);
      await Link(primary.path).delete();
      await File('$root/current/launch').writeAsString('unexpected');
      await expectLater(service.sync('123', [steamProject]), throwsStateError);
      expect(primary.existsSync(), false);
    },
  );
  test(
    'Empty Steam account gets one file, incomplete binary lists fail closed',
    () async {
      await install();
      final primary = await shortcuts('123');
      final service = SteamLibrary(
        home: tmp.path,
        store: store,
        busy: () => false,
      );
      expect(await service.sync('123', [steamProject]), startsWith('Added 1'));
      final data = primary.readAsBytesSync();
      for (var i = 0; i < data.length; i++) {
        expect(
          () => SteamShortcuts.append(Uint8List.sublistView(data, 0, i), []),
          throwsFormatException,
        );
      }
      expect(SteamShortcuts.append(data, []).data, data);
    },
  );

  test('pilot seed never replaces an existing version', () async {
    await install(version: '2.0');
    final before = await Link('$root/current').target();
    await expectLater(install(empty: true), throwsStateError);
    expect(await Link('$root/current').target(), before);
  });
  test('stale approval cannot replace another local build', () async {
    await install(version: '2.0');
    final current = await store.installed(id);
    final before = await Link('$root/current').target();
    await expectLater(
      install(version: '2.0', expected: (version: '2.0', digest: 'changed')),
      throwsStateError,
    );
    await expectLater(
      install(
        version: '2.0',
        expected: (version: '1.0', digest: current!['digest'] as String),
      ),
      throwsStateError,
    );
    expect(await Link('$root/current').target(), before);
  });
  test(
    'renaming a game keeps the launch path and protects edited shortcuts',
    () async {
      await install(name: 'Elemental');
      final old = await desktop.readAsString();
      await install(name: 'Element of Survival', version: '2.0');
      final updated = old.replaceFirst(
        'Name=Elemental',
        'Name=Element of Survival',
      );
      expect(await desktop.readAsString(), updated);
      expect(await store.launch(id, binary), 0);
      await desktop.writeAsString('$updated# custom');
      await expectLater(install(name: 'Another title'), throwsStateError);
      expect(await desktop.readAsString(), '$updated# custom');
      expect((await store.installed(id))!['version'], '2.0');
    },
  );

  test('install, launch, update and uninstall preserve user data', () async {
    expect(await store.installed(id), isNull);
    await install();
    final before = await store.installed(id);
    expect(before!['version'], '1.0');
    expect(before['dev'], false);
    expect(before['sha'], 'a' * 40);
    expect(await store.launch(id, binary), 0);
    expect(await File('$root/current/files/Demo/play.sh').exists(), isFalse);
    final old = await Link('$root/current').target();
    final save = File('$root/$old/files/Demo/slot.dat');
    await save.writeAsString('save');
    final launcher = '$root/current/launch';
    final shortcut = await desktop.readAsString();
    expect(shortcut, contains('Exec="$launcher"'));
    expect((await Process.run(launcher, [])).exitCode, 0);
    await File('/usr/bin/false').copy('${tmp.path}/$binary');
    await install(version: '2.0');
    final after = await store.installed(id);
    expect(after!['version'], '2.0');
    expect(after['dev'], true);
    expect(after['digest'], isNot(before['digest']));
    expect(await desktop.readAsString(), shortcut);
    expect((await Process.run(launcher, [])).exitCode, 1);
    expect(await store.launch(id, binary), 1);
    expect(await store.running(id), isFalse);
    await store.uninstall(id);
    expect(await store.installed(id), isNull);
    expect(await desktop.exists(), isFalse);
    expect(await save.readAsString(), 'save');
  });

  test(
    'failed verification or cancellation never switches the current version',
    () async {
      await install();
      final before = await Link('$root/current').target();
      await expectLater(
        install(digest: 'sha256:${'0' * 64}'),
        throwsFormatException,
      );
      var reads = 0;
      await expectLater(
        install(cancelled: () => ++reads > 3),
        throwsStateError,
      );
      await expectLater(install(executable: '../game'), throwsFormatException);
      await expectLater(store.launch(id, 'Demo/play.sh'), throwsStateError);
      await File('${tmp.path}/$pack').writeAsString('invalid');
      await expectLater(install(), throwsFormatException);
      await File('${tmp.path}/$pack').delete();
      await expectLater(install(), throwsFormatException);
      await File('${tmp.path}/$pack').writeAsString('GDPCdata');
      await File('${tmp.path}/$binary').writeAsString('#!/bin/sh\\necho no');
      await expectLater(install(), throwsFormatException);
      final broken = await archive();
      await broken.writeAsBytes([0, 1, 2]);
      await expectLater(install(file: broken), throwsA(anything));
      expect(await Link('$root/current').target(), before);
      expect(await store.launch(id, binary), 0);
      expect(await Directory(root).list().length, 2);
    },
  );

  test(
    'refuses links, traversal, duplicates, desktop conflicts and untrusted paths',
    () async {
      final outside = File('${tmp.path}/outside');
      await outside.writeAsString('original');
      final link = await Link('${game.path}/sneaky').create(outside.path);
      await expectLater(install(), throwsFormatException);
      await link.delete();
      final traversal = await archive(
        paths: ['--transform=s|^Demo|../outside|', 'Demo'],
      );
      await expectLater(install(file: traversal), throwsFormatException);
      final duplicate = await archive(paths: ['Demo', 'Demo']);
      await expectLater(install(file: duplicate), throwsFormatException);
      expect(await store.installed(id), isNull);
      expect(await desktop.exists(), isFalse);
      await desktop.writeAsString('someone else');
      await expectLater(install(), throwsStateError);
      expect(await desktop.readAsString(), 'someone else');
      await expectLater(store.installed('../bad'), throwsArgumentError);
      await Link('$root/current').create(tmp.path);
      await expectLater(store.uninstall(id), throwsStateError);
      expect(await outside.readAsString(), 'original');
    },
  );

  test('a modified pack is never reported as verified or launched', () async {
    await install();
    final old = await Link('$root/current').target();
    final modified = File('$root/$old/files/$pack');
    await modified.writeAsString('GDPCother');
    await expectLater(store.installed(id), throwsStateError);
    await expectLater(store.launch(id, binary), throwsStateError);
    await install();
    expect(await store.launch(id, binary), 0);
    expect(await modified.readAsString(), 'GDPCother');
  });

  test('both launch paths own the lock until the native child exits', () async {
    final source = File('${tmp.path}/wait.c');
    await source.writeAsString('''
#include <unistd.h>
int main(void) {
  for (int i = 0; i < 500 && access("quit",F_OK); i++) usleep(10000);
  unlink("quit");
  return 0;
}
''');
    final cc = await Process.run('cc', [
      source.path,
      '-o',
      '${tmp.path}/$binary',
    ]);
    expect(cc.exitCode, 0, reason: cc.stderr.toString());
    await install();
    for (final shortcut in [false, true]) {
      final exit = shortcut
          ? Process.run('$root/current/launch', []).then((r) => r.exitCode)
          : store.launch(id, binary);
      for (int i = 0; i < 100 && !await store.running(id); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(await store.running(id), true);
      await expectLater(install(version: '2.0'), throwsStateError);
      await expectLater(store.uninstall(id), throwsStateError);
      await File('$root/current/files/Demo/quit').create();
      expect(await exit, 0);
      expect(await store.running(id), false);
    }
  });
  test('sequential releases, opt-in backup and protected leftovers', () async {
    var keep = false;
    store = LinuxStore(dataHome: home, keepPrevious: () => keep);
    List<Directory> releases() => Directory(
      root,
    ).listSync(followLinks: false).whereType<Directory>().toList();
    for (var i = 0; i < 4; i++) {
      await install(version: '1.0.$i');
      expect(releases(), hasLength(1));
    }
    keep = true;
    await install(version: '1.0.4');
    await install(version: '1.0.5');
    expect(releases(), hasLength(2));
    keep = false;
    await install(version: '1.0.6');
    expect(releases(), hasLength(1));
    final save = File('${releases().single.path}/files/Demo/slot.dat');
    await save.writeAsString('preserve');
    final link = Link('$root/release-Manual');
    await link.create(game.path);
    await install(version: '1.0.7');
    expect(await save.readAsString(), 'preserve');
    expect(await link.target(), game.path);
    expect(await store.launch(id, binary), 0);
    expect(releases(), hasLength(2));
  });
}
