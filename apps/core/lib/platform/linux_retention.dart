import 'dart:io';

import 'package:crypto/crypto.dart';

import 'linux_archive.dart';

/// Caller holds the install/launcher lock. No recursive deletes. Unknown
/// children (including empty folders) disqualify the entire candidate.
Future<bool> retireVerified(
  Directory dir,
  Map<String, String> hashes,
  bool Function() inactive,
) async {
  if (hashes.isEmpty || hashes.length > 256 || !inactive()) return false;
  final root = dir.path;
  if (dir.resolveSymbolicLinksSync() != root) return false;
  final mounts = File('/proc/self/mountinfo').readAsLinesSync();
  if (mounts.isEmpty ||
      mounts.any((line) {
        final path = line.split(' ')[4].replaceAll(r'\040', ' ');
        return path == root || path.startsWith('$root/');
      })) {
    return false;
  }
  final directories = <String>{root};
  final files = <String, String>{};
  for (final entry in hashes.entries) {
    checkGamePath(entry.key);
    final path = '$root/${entry.key}';
    files[path] = entry.value;
    var p = File(path).parent;
    while (p.path != root) {
      directories.add(p.path);
      p = p.parent;
    }
  }
  bool regular(String path) =>
      FileSystemEntity.typeSync(path, followLinks: false) ==
          FileSystemEntityType.file &&
      File(path).resolveSymbolicLinksSync() == path;
  final found = dir.listSync(recursive: true, followLinks: false);
  if (found.length != files.length + directories.length - 1 ||
      found.any(
        (e) => e is Directory
            ? !directories.contains(e.path)
            : e is! File || !files.containsKey(e.path),
      )) {
    return false;
  }
  for (final e in files.entries) {
    if (!regular(e.key) ||
        'sha256:${await sha256.bind(File(e.key).openRead()).single}' !=
            e.value) {
      return false;
    }
  }
  final used = await Process.run('/usr/bin/fuser', [
    '-s',
    ...directories,
    ...files.keys,
  ]);
  if (used.exitCode != 1 || used.stderr.toString().isNotEmpty || !inactive()) {
    return false;
  }
  for (final e in files.entries) {
    if (!regular(e.key) ||
        'sha256:${await sha256.bind(File(e.key).openRead()).single}' !=
            e.value ||
        !regular(e.key) ||
        !inactive()) {
      return false;
    }
    File(e.key).deleteSync();
  }
  for (final path
      in directories.toList()..sort((a, b) => b.length.compareTo(a.length))) {
    if (!inactive() || Directory(path).resolveSymbolicLinksSync() != path) {
      return false;
    }
    Directory(path).deleteSync();
  }
  return true;
}
