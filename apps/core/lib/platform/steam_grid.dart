import 'dart:io';

// Steam uses unsigned shortcut IDs. Also respect customized art saved by
// clients that use signed IDs or the extended shortcut game ID.
class SteamGrid {
  SteamGrid(String config) : dir = Directory('$config/grid') {
    refresh();
  }
  final Directory dir;
  final _files = <String>{};
  static FileSystemEntityType _type(String path) =>
      FileSystemEntity.typeSync(path, followLinks: false);

  void refresh() {
    _files.clear();
    final type = _type(dir.path);
    if (type == FileSystemEntityType.notFound) return;
    if (type != FileSystemEntityType.directory ||
        dir.resolveSymbolicLinksSync() != dir.path) {
      throw StateError('Check the Steam artwork folder.');
    }
    for (final item in dir.listSync(followLinks: false)) {
      final name = item.path.split('/').last.toLowerCase();
      _files.add(name.split('.').first);
    }
  }

  Iterable<String> _aliases(int id) => [
    '$id',
    '${id.toSigned(32)}',
    ((BigInt.from(id) << 32) + BigInt.from(0x02000000)).toString(),
  ];
  bool taken(int id, String slot) =>
      _aliases(id).any((s) => _files.contains('$s$slot'));
  bool hasArt(int id) =>
      const ['p', '', '_icon', '_hero', '_logo'].any((s) => taken(id, s));
  String path(int id, String slot) => '${dir.path}/$id$slot.png';

  // A same-filesystem hard link makes each complete, flushed PNG visible
  // atomically. No rename-over or copying through a user-supplied symlink.
  void publish(int id, String slot, File staged) {
    if (_type(dir.path) == FileSystemEntityType.notFound) dir.createSync();
    refresh();
    if (taken(id, slot)) return;
    final link = Process.runSync('/usr/bin/ln', [
      '-T',
      '--',
      staged.path,
      path(id, slot),
    ]);
    if (link.exitCode != 0) throw StateError('Could not sync Steam artwork.');
  }
}
