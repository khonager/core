import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

typedef _Rename = Int32 Function(Pointer<Uint8>, Pointer<Uint8>, Uint32);
typedef _Malloc = Pointer<Uint8> Function(IntPtr);
typedef _Free = Void Function(Pointer<Uint8>);

/// Darwin's same-volume, all-or-nothing swap. Never fall back to an unlink
/// followed by a move. RENAME_EXCL also protects a concurrent first install.
void renameMacApp(String candidate, String live, bool swap) {
  if (!Platform.isMacOS) throw UnsupportedError('macOS is required.');
  final lib = DynamicLibrary.process();
  final rename = lib
      .lookupFunction<
        _Rename,
        int Function(Pointer<Uint8>, Pointer<Uint8>, int)
      >('renamex_np');
  final malloc = lib.lookupFunction<_Malloc, Pointer<Uint8> Function(int)>(
    'malloc',
  );
  final free = lib.lookupFunction<_Free, void Function(Pointer<Uint8>)>('free');
  final from = [...utf8.encode(candidate), 0];
  final to = [...utf8.encode(live), 0];
  final p = malloc(from.length + to.length);
  if (p == nullptr) throw StateError('Insufficient memory to activate app.');
  try {
    p.asTypedList(from.length + to.length).setAll(0, [...from, ...to]);
    if (rename(p, p + from.length, swap ? 2 : 4) != 0) {
      throw const FileSystemException('Unable to activate the verified app.');
    }
  } finally {
    free(p);
  }
}

void macExecutable(String path) {
  final lib = DynamicLibrary.process();
  final chmod = lib
      .lookupFunction<
        Int32 Function(Pointer<Uint8>, Uint32),
        int Function(Pointer<Uint8>, int)
      >('chmod');
  final malloc = lib.lookupFunction<_Malloc, Pointer<Uint8> Function(int)>(
    'malloc',
  );
  final free = lib.lookupFunction<_Free, void Function(Pointer<Uint8>)>('free');
  final name = [...utf8.encode(path), 0];
  final p = malloc(name.length);
  if (p == nullptr) throw StateError('Not enough memory.');
  try {
    p.asTypedList(name.length).setAll(0, name);
    if (chmod(p, 0x1ed) != 0) {
      throw const FileSystemException('Could not set app permissions.');
    }
  } finally {
    free(p);
  }
}

/// Read the fat header and the referenced Mach-O headers without requiring
/// Xcode command-line tools on the receiving Mac.
Future<void> verifyMacUniversal(File executable) async {
  const invalid = FormatException('Expected Universal arm64 and Intel code.');
  final handle = await executable.open();
  try {
    final length = await handle.length();
    if (length < 48) throw invalid;
    final header = ByteData.sublistView(await handle.read(48));
    if (header.getUint32(0) != 0xcafebabe || header.getUint32(4) != 2) {
      throw invalid;
    }
    final architectures = {0x0100000c, 0x01000007};
    var last = 48;
    for (final index in [8, 28]) {
      final cpu = header.getUint32(index);
      final offset = header.getUint32(index + 8);
      final size = header.getUint32(index + 12);
      if (!architectures.remove(cpu) ||
          offset < last ||
          size < 32 ||
          offset + size > length) {
        throw invalid;
      }
      await handle.setPosition(offset);
      final bytes = ByteData.sublistView(await handle.read(8));
      if (bytes.getUint32(0, Endian.little) != 0xfeedfacf ||
          bytes.getUint32(4, Endian.little) != cpu) {
        throw invalid;
      }
      last = offset + size;
    }
  } finally {
    await handle.close();
  }
}

/// Some verified Flutter previews are thin Apple silicon executables.
/// Do not accept a dylib, Intel binary or truncated command area as an app.
Future<void> verifyMacArm64(File executable) async {
  const invalid = FormatException('Expected a native arm64 application.');
  final input = await executable.open();
  try {
    final size = await input.length();
    if (size < 32) throw invalid;
    final header = ByteData.sublistView(await input.read(32));
    int field(int offset) => header.getUint32(offset, Endian.little);
    final count = field(16), bytes = field(20);
    if (field(0) != 0xfeedfacf ||
        field(4) != 0x0100000c ||
        field(12) != 2 ||
        count == 0 ||
        bytes < count * 8 ||
        bytes > size - 32) {
      throw invalid;
    }
  } finally {
    await input.close();
  }
}
