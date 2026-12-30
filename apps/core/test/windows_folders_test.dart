import 'dart:io';

import 'package:core_app/platform/windows_folders.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:win32/win32.dart';

void main() {
  test('Only a conclusive local attribute probe can authorize a path', () {
    Win32Result<int> failed(WIN32_ERROR error) =>
        Win32Result(value: 0xffffffff, error: error);
    Win32Result<int> ok(int bits) =>
        Win32Result(value: bits, error: ERROR_SUCCESS);
    bool check(List<Win32Result<int>> reads, {bool optional = true}) =>
        windowsPathComponent(
          () => reads.removeAt(0),
          mayBeMissing: optional,
          directoryRequired: true,
        );
    final denied = throwsA(isA<FileSystemException>());
    final valid = ok(FILE_ATTRIBUTE_DIRECTORY);
    final missing = failed(ERROR_FILE_NOT_FOUND);
    for (final code in [
      ERROR_SUCCESS,
      ERROR_LOCK_VIOLATION,
      ERROR_SHARING_VIOLATION,
    ]) {
      final transient = failed(code);
      expect(check([transient, valid]), isTrue);
      expect(check([transient, missing]), isFalse);
      expect(() => check([transient, missing], optional: false), denied);
      expect(() => check([transient, transient, valid]), denied);
      expect(() => check([transient, failed(ERROR_ACCESS_DENIED)]), denied);
      expect(
        () => check([
          transient,
          ok(FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT),
        ]),
        denied,
      );
      expect(() => check([transient, ok(FILE_ATTRIBUTE_NORMAL)]), denied);
    }
    expect(() => check([failed(ERROR_ACCESS_DENIED), valid]), denied);
    expect(() => check([ok(FILE_ATTRIBUTE_REPARSE_POINT), valid]), denied);
    expect(() => check([missing], optional: false), denied);
  });

  test('Only absolute local paths with ordinary components reach Win32', () {
    expect(
      windowsLocalPath('D:/Core apps/Ω/tool+2.exe'),
      r'D:\Core apps\Ω\tool+2.exe',
    );
    expect(windowsLocalPath(r'C:\'), r'C:\');
    for (final unsafe in [
      '',
      'relative',
      r'C:relative',
      r'\rooted',
      r'\\server\share',
      r'\\?\C:\foo',
      r'\\.\C:\foo',
      r'C:\temp\..\other',
      r'C:\temp\.\other',
      r'C:\temp\\a',
      r'C:\temp\name.',
      r'C:\temp\name ',
      r'C:\temp\foo:bar',
      r'C:\temp\*',
      r'C:\temp\com1.txt',
      r'C:\temp\LPT²',
      r'C:\temp\aux .zip',
      r'C:\temp\NUL',
      r'C:\temp\CONOUT$',
      'C:\\temp\\a\u0000b',
      'C:\\${'a' * 256}',
    ]) {
      expect(
        () => windowsLocalPath(unsafe),
        throwsA(isA<FileSystemException>()),
        reason: unsafe,
      );
    }
  });

  test(
    'A link or junction cannot hide an existing or a missing target',
    () async {
      final root = await Directory.systemTemp.createTemp('core-folder-test-');
      addTearDown(() => root.delete(recursive: true));
      final real = await Directory('${root.path}/actual').create();
      final existing = await File(
        '${real.path}/proof',
      ).writeAsString('unchanged');
      final alias = await Link('${root.path}/alias').create(real.absolute.path);
      checkWritableWindowsFolder(real);
      checkWindowsPath(existing.path);
      checkWindowsPath('${real.path}/new/file', allowMissing: true);
      final denied = throwsA(isA<FileSystemException>());
      expect(() => checkWindowsFolder(Directory(existing.path)), denied);
      expect(() => checkWindowsPath('${real.path}/missing'), denied);
      expect(
        () => checkWindowsPath('${existing.path}/child', allowMissing: true),
        denied,
      );
      for (final tail in ['', '/proof', '/missing/file']) {
        expect(
          () => checkWindowsPath('${alias.path}$tail', allowMissing: true),
          denied,
        );
      }
      expect(await existing.readAsString(), 'unchanged');
    },
  );

  test(
    'Read disk availability and veto an open executable without writing',
    () async {
      final root = await Directory.systemTemp.createTemp('core-space-test-');
      addTearDown(() => root.delete(recursive: true));
      expect(windowsFreeBytes(root), greaterThan(0));
      final file = File('${root.path}/test.exe');
      expect(windowsExecutableIdle(file), isFalse);
      await file.writeAsString('unchanged');
      expect(windowsExecutableIdle(file), isTrue);
      final handle = await file.open(mode: FileMode.append);
      try {
        expect(windowsExecutableIdle(file), isFalse);
      } finally {
        await handle.close();
      }
      expect(await file.readAsString(), 'unchanged');
    },
    skip: !Platform.isWindows,
  );
}
