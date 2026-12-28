import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'mac_posix.dart';

const _invalid = FormatException('Invalid macOS app archive.');
const _mib = 1024 * 1024;

extension on Uint8List {
  int u16(int n) => ByteData.sublistView(this).getUint16(n, Endian.little);
  int u32(int n) => ByteData.sublistView(this).getUint32(n, Endian.little);
}

extension on RandomAccessFile {
  Future<Uint8List> exact(int n) async {
    final bytes = await read(n);
    if (bytes.length != n) throw _invalid;
    return bytes;
  }

  Stream<List<int>> packed(int remaining) async* {
    while (remaining > 0) {
      final bytes = await exact(remaining.clamp(0, 8192));
      remaining -= bytes.length;
      yield bytes;
    }
  }
}

final _crcTable = List<int>.generate(256, (value) {
  for (var i = 0; i < 8; i++) {
    value = (value >> 1) ^ (value.isOdd ? 0xedb88320 : 0);
  }
  return value;
});

Future<String> _name(RandomAccessFile input, int length, int extra) async {
  if (length == 0 || length > 1024 || extra > 4096) throw _invalid;
  final name = ascii.decode(await input.exact(length));
  final metadata = await input.exact(extra);
  for (int i = 0; i < extra;) {
    // Timestamps and Unix uid/gid only. Never alternate names or ZIP64.
    if (i + 4 > extra || !const {0x5455, 0x7875}.contains(metadata.u16(i))) {
      throw _invalid;
    }
    i += 4 + metadata.u16(i + 2);
    if (i > extra) throw _invalid;
  }
  return name;
}

bool _component(String name) =>
    RegExp(r'^[ -~]{1,255}$').hasMatch(name) &&
    !name.contains(RegExp(r'[:\\/]')) &&
    !name.startsWith('._') &&
    name != '__MACOSX' &&
    name.trim() == name &&
    !name.endsWith('.');

class _Entry {
  _Entry(this.name, Uint8List fields)
    : flags = fields.u16(8),
      method = fields.u16(10),
      crc = fields.u32(16),
      packed = fields.u32(20),
      size = fields.u32(24),
      mode = fields.u32(38) >> 16,
      offset = fields.u32(42);
  final String name;
  final int flags, method, crc, packed, size, mode, offset;
  bool get dir => name.endsWith('/');
  bool get link => mode >> 12 == 10;
  bool get executable => mode & 0x49 != 0;
  String get path => dir ? name.substring(0, name.length - 1) : name;

  void check(String bundle) {
    final parts = path.split('/');
    final kind = mode >> 12;
    if (parts.length > 48 ||
        !parts.every(_component) ||
        parts.first != bundle ||
        (parts.length == 1 ? !dir : parts[1] != 'Contents') ||
        (parts.length == 2 && !dir) ||
        flags & ~0x0806 != 0 ||
        (method != 0 && method != 8) ||
        (method == 0 && packed != size) ||
        (dir && (size != 0 || link)) ||
        mode & 0xe00 != 0 ||
        (kind != 0 && kind != (dir ? 4 : 8) && !link) ||
        (link && size > 512) ||
        packed > 512 * _mib ||
        size > 768 * _mib) {
      throw _invalid;
    }
  }

  // The one accepted link graph is Apple's versioned framework convention.
  // Links cannot be ancestors of entries and are created after all files.
  void checkLink(String destination, String bundle) {
    final tail = path.substring(bundle.length + 1).split('/');
    if (tail.length < 4 ||
        tail[1] != 'Frameworks' ||
        !tail[2].endsWith('.framework')) {
      throw _invalid;
    }
    if (tail.length == 5 &&
        tail[3] == 'Versions' &&
        tail[4] == 'Current' &&
        RegExp(r'^[A-Z0-9]+$').hasMatch(destination)) {
      return;
    }
    if (tail.length == 4 &&
        tail[3] != 'Versions' &&
        destination == 'Versions/Current/${tail.last}') {
      return;
    }
    throw _invalid;
  }
}

Future<List<_Entry>> _directory(RandomAccessFile input, String bundle) async {
  final size = await input.length();
  if (size < 22) throw _invalid;
  await input.setPosition(size - 22);
  final end = await input.exact(22);
  final count = end.u16(10), start = end.u32(16);
  if (end.u32(0) != 0x06054b50 ||
      end.u32(4) != 0 ||
      end.u16(8) != count ||
      count == 0 ||
      count > 8192 ||
      start + end.u32(12) != size - 22 ||
      end.u16(20) != 0) {
    throw _invalid;
  }
  await input.setPosition(start);
  final entries = <_Entry>[];
  final paths = <String, String>{};
  final leaves = <String>{}, explicit = <String>{};
  var total = 0;
  for (var i = 0; i < count; i++) {
    final row = await input.exact(46);
    if (row.u32(0) != 0x02014b50 ||
        row.u32(32) != 0 ||
        row.u32(38) & 0x400 != 0) {
      throw _invalid;
    }
    final name = await _name(input, row.u16(28), row.u16(30));
    final entry = _Entry(name, row)..check(bundle);
    total += entry.size;
    if (total > 1024 * _mib || !explicit.add(entry.path)) throw _invalid;
    var prefix = '';
    for (final chunk in entry.path.split('/')) {
      prefix = prefix.isEmpty ? chunk : '$prefix/$chunk';
      final key = prefix.toLowerCase();
      if (leaves.contains(key) ||
          (!entry.dir && prefix == entry.path && paths.containsKey(key)) ||
          (paths[key] != null && paths[key] != prefix)) {
        throw _invalid;
      }
      paths[key] = prefix;
    }
    if (!entry.dir) leaves.add(entry.path.toLowerCase());
    entries.add(entry);
  }
  if (await input.position() != size - 22 ||
      !explicit.contains('$bundle/Contents/Info.plist')) {
    throw _invalid;
  }
  entries.sort((a, b) => a.offset.compareTo(b.offset));
  await input.setPosition(0);
  return entries;
}

/// Extract only a single app into a new private directory. Keep compressed
/// bytes private after hashing, then decode with the same file handle. No
/// system unarchiver sees untrusted names or follows archive symlinks.
Future<Directory> extractMacBundle({
  required File archive,
  required Directory stage,
  required String bundle,
  required int size,
  required String digest,
}) async {
  if (!_component(bundle) ||
      !bundle.endsWith('.app') ||
      size < 22 ||
      size > 512 * _mib ||
      await FileSystemEntity.type(archive.path, followLinks: false) !=
          FileSystemEntityType.file ||
      await archive.length() != size ||
      !await stage.list().isEmpty) {
    throw _invalid;
  }
  final copy = File('${stage.path}/payload.zip');
  await copy.create(exclusive: true);
  await archive.openRead(0, size).pipe(copy.openWrite());
  final input = await copy.open();
  try {
    final actual = await sha256.bind(input.packed(size)).single;
    if (actual.toString() != digest || await input.length() != size) {
      throw const FormatException('The macOS download checksum did not match.');
    }
    final links = <String, String>{};
    final entries = await _directory(input, bundle);
    for (final entry in entries) {
      if (await input.position() != entry.offset) throw _invalid;
      final row = await input.exact(30);
      if (row.u32(0) != 0x04034b50 ||
          row.u16(6) != entry.flags ||
          row.u16(8) != entry.method ||
          row.u32(14) != entry.crc ||
          row.u32(18) != entry.packed ||
          row.u32(22) != entry.size ||
          await _name(input, row.u16(26), row.u16(28)) != entry.name) {
        throw _invalid;
      }
      final file = File('${stage.path}/${entry.path}');
      if (entry.dir) {
        await Directory(file.path).create(recursive: true);
      } else {
        await file.parent.create(recursive: true);
        if (!entry.link) await file.create(exclusive: true);
      }
      final target = entry.dir || entry.link
          ? null
          : await file.open(mode: FileMode.writeOnly);
      var length = 0, crc = 0xffffffff;
      final bytes = input.packed(entry.packed);
      final link = BytesBuilder();
      try {
        final stream = entry.method == 0
            ? bytes
            : ZLibDecoder(raw: true).bind(bytes);
        await for (final chunk in stream) {
          length += chunk.length;
          if (length > entry.size) throw _invalid;
          for (final byte in chunk) {
            crc = (crc >> 8) ^ _crcTable[(crc ^ byte) & 255];
          }
          if (entry.link) link.add(chunk);
          await target?.writeFrom(chunk);
        }
        if (length != entry.size || (crc ^ 0xffffffff) != entry.crc) {
          throw _invalid;
        }
      } finally {
        await target?.close();
      }
      if (entry.link) {
        final destination = ascii.decode(link.takeBytes());
        entry.checkLink(destination, bundle);
        links[file.path] = destination;
      } else if (!entry.dir && entry.executable) {
        macExecutable(file.path);
      }
    }
    final end = await input.position();
    await input.setPosition(size - 22);
    if ((await input.exact(22)).u32(16) != end) throw _invalid;
    for (final link in links.entries) {
      await Link(link.key).create(link.value);
    }
    for (final path in links.keys) {
      if (await FileSystemEntity.type(path) == FileSystemEntityType.notFound) {
        throw _invalid;
      }
    }
    return Directory('${stage.path}/$bundle');
  } finally {
    await input.close();
    await copy.delete();
  }
}
