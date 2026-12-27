import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

part 'linux_zip.dart';
part 'linux_delta.dart';

const _mib = 1024 * 1024;
final _component = RegExp(r'^[A-Za-z0-9_][A-Za-z0-9_.+ -]{0,127}$');

/// Catalog and archive names always use relative POSIX paths. No path rewriting.
void checkGamePath(String path) {
  if (path.length > 255 || !path.split('/').every(_component.hasMatch)) {
    throw const FormatException('Unsafe game file name.');
  }
}

bool _keep(String path, Set<String> required) =>
    required.contains(path) || path.endsWith('.txt') || path.endsWith('.md');

class _Hash implements Sink<Digest> {
  late String value;

  @override
  void add(Digest data) => value = 'sha256:$data';

  @override
  void close() {}
}

class _Reader {
  _Reader(Stream<List<int>> stream, this.cancelled)
    : input = StreamIterator(stream);

  final StreamIterator<List<int>> input;
  final bool Function() cancelled;
  List<int> _block = const [];
  int _offset = 0;
  int _expanded = 0;

  Future<Uint8List> read(int count, {bool allowEnd = false}) async {
    final bytes = Uint8List(count);
    int written = 0;
    while (written < count) {
      if (cancelled()) throw StateError('Installation cancelled.');
      if (_offset == _block.length) {
        if (!await input.moveNext()) {
          if (allowEnd && written == 0) return Uint8List(0);
          throw const FormatException('Truncated game archive.');
        }
        _block = input.current;
        _offset = 0;
        _expanded += _block.length;
        if (_expanded > 1024 * _mib) {
          throw const FormatException('Game exceeds the 1 GiB unpacked limit.');
        }
      }
      final size = (_block.length - _offset).clamp(0, count - written);
      bytes.setRange(written, written + size, _block, _offset);
      written += size;
      _offset += size;
    }
    return bytes;
  }

  static String field(Uint8List header, int start, int length) {
    final bytes = header.sublist(start, start + length);
    final end = bytes.indexOf(0);
    if (end < 0) return ascii.decode(bytes);
    if (bytes.skip(end).any((b) => b != 0)) {
      throw const FormatException('Invalid tar field.');
    }
    return ascii.decode(bytes.sublist(0, end));
  }

  static int octal(Uint8List header, int start, int length) {
    final text = ascii
        .decode(header.sublist(start, start + length))
        .replaceAll('\x00', ' ')
        .trim();
    if (!RegExp(r'^[0-7]+$').hasMatch(text)) {
      throw const FormatException('Invalid tar number.');
    }
    return int.parse(text, radix: 8);
  }

  Future<Map<String, String>> extractTar(
    Directory target,
    Set<String> required,
    bool Function(String path, bool directory, int size)? allowTarEntry,
  ) async {
    final seen = <String>{};
    final hashes = <String, String>{};
    while (true) {
      final header = await read(512);
      if (header.every((b) => b == 0)) break;
      final checksum = octal(header, 148, 8);
      header.fillRange(148, 156, 32);
      if (header.reduce((a, b) => a + b) != checksum ||
          ascii.decode(header.sublist(257, 262)) != 'ustar' ||
          header.sublist(345, 500).any((b) => b != 0)) {
        throw const FormatException('Invalid or unsupported tar header.');
      }
      final type = header[156];
      final dir = type == 53; // Plain directories and regular files only.
      if (!dir && type != 48 && type != 0) {
        throw const FormatException(
          'Links and special entries are not supported.',
        );
      }
      var path = field(header, 0, 100);
      if (dir && path.endsWith('/')) path = path.substring(0, path.length - 1);
      checkGamePath(path);
      final size = octal(header, 124, 12);
      if (!seen.add(path) || seen.length > 4096 || (dir && size != 0)) {
        throw const FormatException('Invalid or duplicate game entry.');
      }
      if (allowTarEntry != null && !allowTarEntry(path, dir, size)) {
        throw const FormatException('Unexpected Core archive entry.');
      }
      if (dir) continue;
      // Core updates use an explicit per-entry policy. For games, do not
      // unpack extra scripts, libraries or executable helpers.
      final keep = allowTarEntry != null || _keep(path, required);
      final file = File('${target.path}/$path');
      if (keep) {
        if (size == 0 && required.contains(path)) {
          throw const FormatException('Missing required game data.');
        }
        await file.create(recursive: true, exclusive: true);
      }
      final output = keep ? await file.open(mode: FileMode.writeOnly) : null;
      final hash = _Hash();
      final sink = sha256.startChunkedConversion(hash);
      try {
        for (var left = size; left > 0;) {
          final chunk = await read(left.clamp(0, 65536));
          if (output != null) {
            sink.add(chunk);
            await output.writeFrom(chunk);
          }
          left -= chunk.length;
        }
      } finally {
        sink.close();
        await output?.close();
      }
      if (keep) hashes[path] = hash.value;
      await read((-size) % 512);
    }
    // Consume the gzip trailer as well. Never accept a second archive.
    for (int i = 0; ; i++) {
      final pad = await read(512, allowEnd: i > 0);
      if (pad.isEmpty) break;
      if (i > 2048 || pad.any((b) => b != 0)) {
        throw const FormatException('Invalid game archive trailer.');
      }
    }
    if (!hashes.keys.toSet().containsAll(required)) {
      throw const FormatException('Required game files missing.');
    }
    return hashes;
  }
}

/// Only a fresh, private staging directory is ever passed to this decoder.
const transConfigPath = 'data/flutter_assets/.env';
const jreMarkers = {'jre/.extracted', 'jre/.jre_installed'};
Future<Map<String, String>> extractGame({
  bool allowJreMarkers = false,
  bool allowTransConfig = false,
  required File archive,
  required Directory target,
  required Set<String> files,
  required int size,
  required String digest,
  required bool Function() cancelled,
  bool Function(String path, bool directory, int size)? allowTarEntry,
}) async {
  if (size <= 0 || size > 512 * _mib || await archive.length() != size) {
    throw const FormatException(
      'Incorrect download size or larger than 512 MiB.',
    );
  }
  final hash = _Hash();
  final sink = sha256.startChunkedConversion(hash);
  var received = 0;
  final stream = archive.openRead().map((bytes) {
    received += bytes.length;
    if (received > size) {
      throw const FormatException('Download grew during verification.');
    }
    sink.add(bytes);
    return bytes;
  });
  // Downloads may have .part names. Confirm the signature again during
  // extraction, hashing the very same stream that supplies the payloads.
  final magic = await archive.openRead(0, 4).expand((b) => b).toList();
  final zip =
      magic.length == 4 && Uint8List.fromList(magic).u32(0) == 0x04034b50;
  if (allowTarEntry != null && zip) {
    throw const FormatException('Expected a Core tar.gz.');
  }
  if (!zip && (magic.length < 2 || magic[0] != 0x1f || magic[1] != 0x8b)) {
    throw const FormatException('Expected a game ZIP or tar.gz.');
  }
  final reader = _Reader(zip ? stream : gzip.decoder.bind(stream), cancelled);
  late final Map<String, String> result;
  try {
    result = zip
        ? await reader.extractZip(
            target,
            files,
            allowJreMarkers,
            allowTransConfig,
          )
        : await reader.extractTar(target, files, allowTarEntry);
  } finally {
    await reader.input.cancel();
    sink.close();
  }
  if (received != size || hash.value != digest) {
    throw const FormatException('Game download checksum mismatch.');
  }
  return result;
}
