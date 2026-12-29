import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:core_app/domain/project.dart';
import 'package:core_app/platform/linux_store.dart';
import 'package:core_app/platform/steam_art.dart';
import 'package:core_app/platform/steam_library.dart';
import 'package:core_app/platform/steam_shortcuts.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

import 'steam_fixture.dart' as cases;

void main() {
  if (!LinuxStore.supported) return;
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'Steam aliases, unknown ownership, grid filenames, played and customized shortcuts',
    cases.main,
  );

  test(
    'Steam sync upgrades a verified EOS shortcut and installs only missing PNGs once',
    () async {
      final tmp = await Directory.systemTemp.createTemp('core-steam-');
      addTearDown(() => tmp.delete(recursive: true));
      final store = LinuxStore(dataHome: tmp.path);
      const project = Project(
        id: 'elemental',
        name: SteamShortcuts.oldEos,
        repository: 'khonager/core',
        description: '',
        linuxX64: {'executable': 'Demo/game.x86_64'},
      );
      final config = await Directory(
        '${tmp.path}/.local/share/Steam/userdata/123/config',
      ).create(recursive: true);
      final grid = await Directory('${config.path}/grid').create();
      final demo = await Directory('${tmp.path}/Demo').create();
      await File('/usr/bin/true').copy('${demo.path}/game.x86_64');
      await File('${demo.path}/game.pck').writeAsString('GDPCdemo');
      final tar = File('${tmp.path}/test.tar.gz');
      expect(
        (await Process.run('tar', [
          '-czf',
          tar.path,
          '-C',
          tmp.path,
          'Demo',
        ])).exitCode,
        0,
      );
      final digest = 'sha256:${await sha256.bind(tar.openRead()).single}';
      Future<void> install(String version) => store.install(
        id: project.id,
        name: project.name,
        executable: 'Demo/game.x86_64',
        requiredFiles: ['Demo/game.pck'],
        archive: tar,
        digest: digest,
        size: tar.lengthSync(),
        version: version,
        dev: true,
        sha: 'a' * 40,
        cancelled: () => false,
      );
      await install('1.0');
      final launcher = (await store.verifiedShortcut(
        project.id,
        'Demo/game.x86_64',
      ))!;
      final old = SteamShortcuts.append(SteamShortcuts.empty, [
        (name: project.name, launcher: launcher),
      ]).data;
      final id = ByteData.sublistView(
        old,
      ).getUint32(latin1.decode(old).indexOf('appid\x00') + 6, Endian.little);
      final shortcuts = File('${config.path}/shortcuts.vdf')
        ..writeAsBytesSync(old);
      final custom = File('${grid.path}/${id}_hero.jpg')
        ..writeAsStringSync('mine');
      final sync = SteamLibrary(
        home: tmp.path,
        store: store,
        busy: () => false,
      );
      expect(
        await sync.sync('123', [project]),
        contains('Synced Steam artwork'),
      );
      final repaired = shortcuts.readAsBytesSync();
      expect(latin1.decode(repaired), contains(SteamShortcuts.eos));
      expect(latin1.decode(repaired), contains('${grid.path}/${id}_icon.png'));
      expect(custom.readAsStringSync(), 'mine');
      expect(File('${grid.path}/${id}_hero.png').existsSync(), isFalse);
      for (final slot in SteamArt.sizes.keys.where((s) => s != '_hero')) {
        final bytes = File('${grid.path}/$id$slot.png').readAsBytesSync();
        expect(bytes.take(8), [137, 80, 78, 71, 13, 10, 26, 10]);
        final data = ByteData.sublistView(bytes);
        expect((data.getUint32(16), data.getUint32(20)), SteamArt.sizes[slot]);
      }
      final backup = config
          .listSync(recursive: true)
          .whereType<File>()
          .singleWhere((f) => f.path.endsWith('.original'));
      expect(backup.readAsBytesSync(), old);
      await install('2.0');
      expect(await sync.sync('123', [project]), contains('already'));
      expect(shortcuts.readAsBytesSync(), repaired);
      expect((await Process.run(launcher, [])).exitCode, 0);
      await custom.delete();
      expect(
        await sync.sync('123', [project]),
        contains('Synced Steam artwork'),
      );
      expect(File('${grid.path}/${id}_hero.png').existsSync(), isTrue);
      expect(shortcuts.readAsBytesSync(), repaired);
    },
  );
}
