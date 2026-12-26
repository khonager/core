import 'dart:io';

import 'package:core_app/platform/linux_store.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  if (!LinuxStore.supported) return;
  late Directory tmp;
  late LinuxStore store;
  late File archive;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('core-zip-');
    store = LinuxStore(dataHome: tmp.path);
    archive = File('${tmp.path}/asset.part');
  });
  tearDown(() => tmp.delete(recursive: true));

  Future<void> fixture(String mode) async {
    final result = await Process.run('python3', [
      '-c',
      r'''
import struct,sys,zipfile
path,mode=sys.argv[1:]
with zipfile.ZipFile(path, 'w', compression=zipfile.ZIP_DEFLATED) as z:
    z.writestr('Demo/',b'')
    z.write('/usr/bin/true','Demo/game')
    z.writestr('Demo/game.pck',b'GDPC-data',compress_type=zipfile.ZIP_STORED)
    z.writestr('Demo/ignored.sh',b'exit 7')
    if mode=='duplicate': z.writestr('Demo/game',b'no')
    if mode=='escape': z.writestr('../escaped',b'no')
    if mode=='symlink':
        symlink=zipfile.ZipInfo('Demo/link')
        symlink.external_attr=0o120777 << 16
        z.writestr(symlink,'/tmp')
data=bytearray(open(path,'rb').read())
if mode=='corrupt': data[data.index(b'GDPC-data')]=0
if mode=='long': data.extend(b'trailing')
if mode=='truncated': del data[-1:]
if mode=='size': struct.pack_into('<I',data,22,2**31)
if mode=='mismatch': data[data.index(b'PK\x01\x02')+46]=ord('X')
open(path,'wb').write(data)
''',
      archive.path,
      mode,
    ]);
    expect(result.exitCode, 0, reason: result.stderr.toString());
  }

  Future<void> install({String? digest, bool Function()? cancelled}) async {
    await store.install(
      id: 'demo',
      name: 'Demo',
      executable: 'Demo/game',
      requiredFiles: ['Demo/game.pck'],
      archive: archive,
      digest:
          digest ?? 'sha256:${await sha256.bind(archive.openRead()).single}',
      size: await archive.length(),
      version: '1.0.0',
      dev: true,
      sha: null,
      cancelled: cancelled ?? () => false,
    );
  }

  test('ZIP in a .part file installs only approved native files', () async {
    await fixture('valid');
    await install();
    expect(await store.launch('demo', 'Demo/game'), 0);
    expect(
      (await store.installed('demo'))!['files'].keys,
      unorderedEquals(['Demo/game', 'Demo/game.pck']),
    );
    await store.uninstall('demo');
  });

  test('invalid ZIPs cannot replace an existing installation', () async {
    await fixture('valid');
    await install();
    final current = Link('${tmp.path}/khonager-core/games/demo/current');
    final before = await current.target();
    await expectLater(
      install(digest: 'sha256:${'0' * 64}'),
      throwsFormatException,
    );
    await expectLater(install(cancelled: () => true), throwsStateError);
    for (final mode in [
      'duplicate',
      'escape',
      'symlink',
      'corrupt',
      'truncated',
      'long',
      'size',
      'mismatch',
    ]) {
      await fixture(mode);
      await expectLater(install(), throwsFormatException, reason: mode);
      expect(await current.target(), before);
    }
    expect(await store.launch('demo', 'Demo/game'), 0);
  });
}
