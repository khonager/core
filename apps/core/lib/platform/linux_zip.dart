part of 'linux_archive.dart';

// Classic single-volume ZIP, streaming in local-header order. No password,
// data descriptors, ZIP64, alternate paths, self-extractors or special files.
extension _ZipFields on Uint8List {
  int u16(int offset) =>
      ByteData.sublistView(this).getUint16(offset, Endian.little);
  int u32(int offset) =>
      ByteData.sublistView(this).getUint32(offset, Endian.little);
}

const _invalidZip = FormatException('Invalid or unsupported game ZIP.');
final _crcTable = List<int>.generate(256, (value) {
  for (var i = 0; i < 8; i++) {
    value = (value >> 1) ^ (value.isOdd ? 0xedb88320 : 0);
  }
  return value;
});

extension _Zip on _Reader {
  int get _position => _expanded - _block.length + _offset;

  Future<String> _zipName(int length, int extra) async {
    if (length == 0 || length > 255 || extra > 4096) throw _invalidZip;
    final name = ascii.decode(await read(length));
    final metadata = await read(extra);
    for (int offset = 0; offset < extra;) {
      if (offset + 4 > extra ||
          !const {0x5455, 0x7875, 0x000a}.contains(metadata.u16(offset))) {
        throw _invalidZip;
      }
      offset += 4 + metadata.u16(offset + 2);
      if (offset > extra) throw _invalidZip;
    }
    return name;
  }

  Stream<List<int>> _packedBytes(int length) async* {
    // Bound even a pathological DEFLATE block's transient output.
    while (length > 0) {
      final bytes = await read(length.clamp(0, 8192));
      length -= bytes.length;
      yield bytes;
    }
  }

  Future<Map<String, String>> extractZip(
    Directory target,
    Set<String> required,
    bool allowJreMarkers,
    bool allowTransConfig,
  ) async {
    final entries =
        <
          String,
          ({
            String name,
            int offset,
            int method,
            int flags,
            int crc,
            int size,
            int packed,
          })
        >{};
    final hashes = <String, String>{};
    int expanded = 0;
    var signature = (await read(4)).u32(0);
    while (signature == 0x04034b50) {
      final offset = _position - 4;
      final local = await read(26);
      final flags = local.u16(2), method = local.u16(4);
      final crc = local.u32(10), packed = local.u32(14), size = local.u32(18);
      final name = await _zipName(local.u16(22), local.u16(24));
      final dir = name.endsWith('/');
      final path = dir ? name.substring(0, name.length - 1) : name;
      final marker =
          allowJreMarkers &&
          !dir &&
          size == 0 &&
          required.contains(path) &&
          jreMarkers.contains(path);
      if (!marker &&
          !(allowTransConfig &&
              !dir &&
              required.contains(path) &&
              path == transConfigPath &&
              size == 331)) {
        checkGamePath(path);
      }
      expanded += size;
      if (flags & ~0x0806 != 0 ||
          (method != 0 && method != 8) ||
          (method == 0 && packed != size) ||
          (dir && size != 0) ||
          packed > 512 * _mib ||
          expanded > 1024 * _mib ||
          entries.length >= 4096 ||
          entries.containsKey(path)) {
        throw _invalidZip;
      }
      entries[path] = (
        name: name,
        offset: offset,
        method: method,
        flags: flags,
        crc: crc,
        size: size,
        packed: packed,
      );
      final keep = !dir && _keep(path, required);
      if (keep && size == 0 && required.contains(path) && !marker) {
        throw _invalidZip;
      }
      final file = File('${target.path}/$path');
      if (keep) await file.create(recursive: true, exclusive: true);
      final output = keep ? await file.open(mode: FileMode.writeOnly) : null;
      final hash = _Hash();
      final sink = sha256.startChunkedConversion(hash);
      int actual = 0, checksum = 0xffffffff;
      try {
        final bytes = _packedBytes(packed);
        final decoded = method == 8
            ? ZLibDecoder(raw: true).bind(bytes)
            : bytes;
        await for (final chunk in decoded) {
          actual += chunk.length;
          if (actual > size) throw _invalidZip;
          for (final byte in chunk) {
            checksum = (checksum >> 8) ^ _crcTable[(checksum ^ byte) & 255];
          }
          if (output != null) {
            sink.add(chunk);
            await output.writeFrom(chunk);
          }
        }
        if (actual != size || (checksum ^ 0xffffffff) != crc) throw _invalidZip;
      } finally {
        sink.close();
        await output?.close();
      }
      if (keep) hashes[path] = hash.value;
      signature = (await read(4)).u32(0);
    }

    // The central directory must describe each local entry exactly once.
    // Unix permissions are never applied. Reject symlinks, devices and FIFOs.
    final directory = _position - 4, count = entries.length;
    while (signature == 0x02014b50) {
      final record = await read(42);
      final name = await _zipName(record.u16(24), record.u16(26));
      final dir = name.endsWith('/');
      final entry = entries.remove(
        dir ? name.substring(0, name.length - 1) : name,
      );
      final attributes = record.u32(34);
      final type = attributes >> 28;
      if (entry == null ||
          entry.name != name ||
          entry.flags != record.u16(4) ||
          entry.method != record.u16(6) ||
          entry.crc != record.u32(12) ||
          entry.packed != record.u32(16) ||
          entry.size != record.u32(20) ||
          entry.offset != record.u32(38) ||
          record.u16(30) != 0 ||
          (type != 0 && type != (dir ? 4 : 8)) ||
          attributes & 0x400 != 0) {
        throw _invalidZip;
      }
      await read(record.u16(28));
      signature = (await read(4)).u32(0);
    }
    final directorySize = _position - 4 - directory;
    if (signature != 0x06054b50 || entries.isNotEmpty || count == 0) {
      throw _invalidZip;
    }
    final end = await read(18);
    if (end.u32(0) != 0 ||
        end.u16(4) != count ||
        end.u16(6) != count ||
        end.u32(8) != directorySize ||
        end.u32(12) != directory ||
        !hashes.keys.toSet().containsAll(required)) {
      throw _invalidZip;
    }
    await read(end.u16(16));
    if ((await read(1, allowEnd: true)).isNotEmpty) throw _invalidZip;
    return hashes;
  }
}
