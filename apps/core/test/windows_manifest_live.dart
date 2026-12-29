import 'dart:io';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:core_app/domain/windows_app.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const p = WindowsPolicy.tipstroke;
  final row = <String, dynamic>{
    'project': 'tipstroke',
    'repo': p.repo,
    'channel': 'development',
    'arch': 'windows-x64',
    'version': '0.1.3-dev.220572505',
    'source': '625c031955d580a3f9702af598763c12935b94af',
    'sha256':
        'sha256:db371cf1fa03aac62f202d32a5d8965ec2743446d21891a709bec7b9911b0378',
    'inventory':
        'sha256:52e06a208c4c6e5e7f82950ce6de2813f68daa1078cef64b1cf922c7fd5f108f',
    'bytes': 30689809,
    'id': 954868876,
    'serial': 1,
  };
  final a = WindowsApp.decode(row, p);
  test('only approved project, version and fixed origin', () {
    expect(
      a.url.toString(),
      'https://github.com/khonager/TipStroke/releases/download/windows-v0.1.3-dev.220572505/TipStroke-Windows-x64.zip',
    );
    for (final pair in {
      'project': 'unlisted',
      'repo': 'other/repo',
      'channel': 'stable',
      'arch': 'arm64',
      'source': 'x',
      'version': '0.1.3-dev.42/..',
      'id': -1,
      'bytes': 536870913,
      'url': 'https://example.invalid',
    }.entries) {
      expect(
        () => WindowsApp.decode({...row, pair.key: pair.value}, p),
        throwsFormatException,
      );
    }
    expect(
      () => WindowsApp.decode(
        {
          ...row,
          'serial': 2,
          'version': '0.1.2-dev.999',
          'id': 123,
          'sha256': row['inventory'],
        },
        p,
        prior: a,
      ),
      throwsFormatException,
    );
    expect(() => a.inventory([1, 2]), throwsFormatException);
  });
  test('reject aliases, devices, traversal and invalid inventories', () {
    for (final name in [
      '../x',
      '../root/a',
      'con.txt',
      'a/nul',
      'AUX',
      'App./x',
      'tipstroke.EXE',
      'data/a:stream',
      'folder\\x',
    ]) {
      final data = utf8.encode(
        jsonEncode({name: row['sha256'], p.exe: row['sha256']}),
      );
      final app = WindowsApp.decode({
        ...row,
        'inventory': 'sha256:${sha256.convert(data)}',
      }, p);
      expect(() => app.inventory(data), throwsFormatException);
    }
  });
  test('real approved ZIP, extracted files and launch recheck', () async {
    final stage = await Directory.systemTemp.createTemp('win-proto-');
    addTearDown(() => stage.delete(recursive: true));
    final index = File(Platform.environment['INDEX']!).readAsBytesSync();
    expect(a.inventory(index).length, 94);
    await a.stage(
      File(Platform.environment['ZIP']!),
      stage,
      index,
      () => false,
    );
    expect((await a.verify(stage, index)).existsSync(), true);
    final extra = File('${stage.path}/extra.dll')..writeAsStringSync('x');
    await expectLater(a.verify(stage, index), throwsFormatException);
    extra.deleteSync();
    File('${stage.path}/tipstroke.exe').writeAsStringSync('x');
    await expectLater(a.verify(stage, index), throwsFormatException);
  }, timeout: const Timeout(Duration(minutes: 2)));
}
