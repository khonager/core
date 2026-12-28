import 'dart:io';

import 'package:core_app/domain/mac_release.dart';
import 'package:core_app/platform/mac_native.dart';
import 'package:core_app/platform/mac_posix.dart';
import 'package:core_app/platform/mac_store.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

class _Host extends MacNative {
  bool busy = false, failSwap = false;
  String? opened;

  @override
  Future<void> mark(Directory app, MacRelease release) async {
    await File('${app.path}/receipt').writeAsString(release.id);
  }

  @override
  Future<MacInstalled> inspect(
    Directory app,
    MacRelease release, {
    required bool managed,
  }) async {
    if (managed &&
        await File('${app.path}/receipt').readAsString() != release.id) {
      throw const FormatException();
    }
    final info = await File('${app.path}/Contents/Info.plist').readAsString();
    final exe = File('${app.path}/Contents/MacOS/${release.executable}');
    await verifyMacUniversal(exe);
    if ((await exe.stat()).mode & 0x40 == 0) throw const FormatException();
    return MacInstalled(version: '1.0.$info', build: int.parse(info));
  }

  @override
  Future<void> requireIdle(Directory app, MacRelease release) async {
    if (busy) throw StateError('Fixture in use.');
  }

  @override
  Future<void> launch(Directory app) async {
    opened = app.path;
  }

  @override
  void activate(Directory candidate, Directory live, {required bool swap}) {
    if (failSwap && swap && live.path.contains('/Core Library/')) {
      throw const FileSystemException('Simulated atomic swap failure.');
    }
    final tmp = Directory('${candidate.path}.old');
    if (swap) live.renameSync(tmp.path);
    candidate.renameSync(live.path);
    if (swap) tmp.renameSync(candidate.path);
  }
}

void main() {
  if (!Platform.isLinux && !Platform.isMacOS) return;
  late Directory home;
  late MacStore store;
  late File archive;
  late _Host host;

  setUp(() async {
    home = await Directory.systemTemp.createTemp('core-mac-test-');
    archive = File('${home.path}/download');
    host = _Host();
    store = MacStore.forTesting(home: home, native: host);
  });
  tearDown(() => home.delete(recursive: true));

  Future<MacRelease> fixture(int build, [String kind = 'valid']) async {
    final result = await Process.run('python3', [
      '-c',
      r'''
import struct,sys,zipfile
path,mode,build=sys.argv[1:]
base='Demo.app/Contents/'
cpu1,cpu2=0x01000007,0x0100000c
if mode=='thin':cpu2=cpu1
header=struct.pack('>12I',0xcafebabe,2,cpu1,0,48,32,0,cpu2,0,80,32,0)
binary=header+b''.join(struct.pack('<II',0xfeedfacf,cpu)+bytes(24) for cpu in (cpu1,cpu2))
with zipfile.ZipFile(path,'w',compression=zipfile.ZIP_DEFLATED) as z:
    def put(name,value,mode):
        info=zipfile.ZipInfo(name)
        info.create_system=3
        info.external_attr=mode<<16
        z.writestr(info,value)
    z.writestr('Demo.app/',b'')
    z.writestr(base+'Info.plist',build)
    put(base+'MacOS/Demo',binary,0o100755)
    z.writestr(base+'Resources/demo.pck',b'GDPC'+bytes(4096))
    fw=base+'Frameworks/Foo.framework/'
    put(fw+'Versions/Current','A' if mode!='external' else '/tmp',0o120777)
    put(fw+'Foo','Versions/Current/Foo',0o120777)
    z.writestr(fw+'Versions/A/Foo',b'hello')
    if mode=='through':z.writestr(fw+'Versions/Current/payload',b'hi')
    if mode=='escape':z.writestr(base+'../../escaped',b'hi')
    if mode=='root':z.writestr('Other.app/Contents/MacOS/Other',b'hi')
    if mode=='backslash':z.writestr(base+'..\\escaped',b'hi')
    if mode=='duplicate':z.writestr(base+'Info.plist',b'3')
    if mode=='alias':z.writestr(base+'info.plist',b'4')
    if mode=='colon':z.writestr(base+'a:b',b'4')
    if mode=='appledouble':z.writestr(base+'._Info',b'4')
    if mode=='link':put(base+'Resources/link','../../..',0o120777)
    if mode=='fifo':put(base+'Resources/fifo','bad',0o010644)
data=bytearray(open(path,'rb').read())
if mode=='corrupt':data[data.index(binary)]=0
if mode=='oversize':struct.pack_into('<I',data,data.index(b'PK\x01\x02')+24,2**31)
if mode=='truncated':del data[-4:]
if mode=='mismatch':data[30]=ord('y')
open(path,'wb').write(data)
''',
      archive.path,
      kind,
      '$build',
    ]);
    expect(result.exitCode, 0, reason: result.stderr.toString());
    return MacRelease(
      id: 'demo',
      repo: 'khonager/core',
      tag: 'demo-$build',
      filename: 'Demo.zip',
      bundle: 'Demo.app',
      bundleId: 'org.khonager.demo',
      executable: 'Demo',
      version: '1.0.$build',
      channel: 'development',
      commit: '0' * 40,
      digest: kind == 'sha'
          ? '0' * 64
          : (await sha256.bind(archive.openRead()).single).toString(),
      size: await archive.length() + (kind == 'short' ? 1 : 0),
      assetId: build,
      build: build,
    );
  }

  test(
    'Mac clean install, active update, retained rollback and fixed launch location',
    () async {
      final save = await File('${home.path}/save.dat').writeAsString('my game');
      final first = await fixture(1);
      expect(await store.installed(first), isNull);
      await store.install(first, archive);
      await store.launch(first);
      final opened = host.opened!;
      expect(opened, '${home.path}/Applications/Core Library/Demo.app');
      final link = File('$opened/Contents/Frameworks/Foo.framework/Foo');
      expect(await link.readAsString(), 'hello');
      final next = await fixture(2);
      host.busy = true;
      await expectLater(store.install(next, archive), throwsStateError);
      host.busy = false;
      host.failSwap = true;
      await expectLater(
        store.install(next, archive),
        throwsA(isA<FileSystemException>()),
      );
      expect((await store.installed(first))!.build, 1);
      host.failSwap = false;
      await store.install(next, archive);
      expect((await store.installed(next))!.version, '1.0.2');
      await store.launch(next);
      expect(host.opened, opened);
      final backup = File(
        '${home.path}/Applications/.core-managed/demo/previous/Demo.app/Contents/Info.plist',
      );
      expect(await backup.readAsString(), '1');
      await expectLater(store.install(next, archive), throwsStateError);
      await expectLater(
        store.install(await fixture(1), archive),
        throwsStateError,
      );
      await store.install(await fixture(3), archive);
      expect(await backup.readAsString(), '2');
      expect(await save.readAsString(), 'my game');
    },
  );

  test(
    'Mac rejects malformed and unsafe archives before changing installed files',
    () async {
      final first = await fixture(1);
      await store.install(first, archive);
      for (final kind in [
        'sha',
        'short',
        'escape',
        'backslash',
        'root',
        'duplicate',
        'alias',
        'colon',
        'appledouble',
        'link',
        'external',
        'through',
        'fifo',
        'thin',
        'corrupt',
        'oversize',
        'truncated',
        'mismatch',
      ]) {
        final release = await fixture(2, kind);
        await expectLater(
          store.install(release, archive),
          throwsFormatException,
          reason: kind,
        );
        expect((await store.installed(first))!.build, 1, reason: kind);
      }
      expect(await File('${home.path}/escaped').exists(), isFalse);
    },
  );

  test(
    'Mac refuses unmanaged directories, symlinked destinations and unowned updates',
    () async {
      final first = await fixture(1);
      final external = await home.createTemp('unmanaged-');
      final apps = await Directory('${home.path}/Applications').create();
      final redirect = await Link(
        '${apps.path}/Core Library',
      ).create(external.path);
      await expectLater(
        store.install(first, archive),
        throwsA(isA<FileSystemException>()),
      );
      expect(await external.list().isEmpty, isTrue);
      await redirect.delete();
      final own = await Directory(
        '${apps.path}/Core Library/Demo.app',
      ).create(recursive: true);
      final sentinel = await File(
        '${own.path}/user',
      ).writeAsString('untouched');
      await expectLater(
        store.install(first, archive),
        throwsA(isA<FileSystemException>()),
      );
      expect(await sentinel.readAsString(), 'untouched');
    },
  );
}
