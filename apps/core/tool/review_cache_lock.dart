import 'dart:convert';
import 'dart:io';
import 'package:core_app/platform/catalog_cache_io.dart';

Future<void> main(List<String> args) async {
  if (!Platform.isLinux) throw UnsupportedError('Linux cache only');
  if (args.isNotEmpty) {
    final disk = LinuxCatalogCache(Directory(args.single));
    final lock = File('${disk.root.path}/public-games-v1.lock');
    final handle = await lock.open(mode: FileMode.append);
    try {
      await handle.lock(FileLock.exclusive);
      stdout.writeln('ready');
      await stdin.first.timeout(const Duration(seconds: 10));
    } finally {
      await handle.close();
    }
    return;
  }
  final home = await Directory.systemTemp.createTemp('catalog-lock-test-');
  try {
    final disk = LinuxCatalogCache(home);
    await disk.replace('reviewed', (_) {});
    final child = await Process.start(Platform.resolvedExecutable, [
      Platform.script.toFilePath(),
      home.path,
    ]);
    final ready = await child.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .first
        .timeout(const Duration(seconds: 10));
    if (ready != 'ready') throw StateError('peer failed');
    try {
      await disk.replace('blocked', (_) {});
      throw StateError('failed to exclude concurrent peer');
    } on FileSystemException {
      if (disk.read() != 'reviewed') throw StateError('lost previous cache');
    } finally {
      child.stdin.writeln('finish');
      await child.stdin.close();
      if (await child.exitCode != 0) {
        throw StateError('peer did not stop cleanly');
      }
    }
    await disk.replace('accepted', (value) {
      if (value != 'reviewed') throw StateError('revalidation failed');
    });
    if (disk.read() != 'accepted') throw StateError('update failed');
    stdout.writeln(
      'PASS: second Dart process held OS lock, prior file preserved, commit allowed after unlock',
    );
  } finally {
    await home.delete(recursive: true);
  }
}
