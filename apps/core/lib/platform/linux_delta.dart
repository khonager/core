part of 'linux_archive.dart';

void _requireDelta(bool ok) {
  if (!ok) throw const FormatException('Invalid game update.');
}

/// The caller owns a fresh staging directory. No patch instruction names files.
Future<void> reconstructPack({
  required File base,
  required File patch,
  required File output,
  required int baseSize,
  required int targetSize,
  required String baseDigest,
  required String targetDigest,
  required bool Function() cancelled,
}) async {
  const limit = 512 * _mib;
  _requireDelta(
    baseSize > 0 &&
        targetSize > 0 &&
        baseSize <= limit &&
        targetSize <= limit &&
        await base.length() == baseSize &&
        await patch.length() <= 64 * _mib,
  );
  for (final f in [base, patch]) {
    _requireDelta(
      FileSystemEntity.typeSync(f.path, followLinks: false) ==
          FileSystemEntityType.file,
    );
  }
  _requireDelta(
    'sha256:${await sha256.bind(base.openRead()).single}' == baseDigest,
  );
  // Bound each inflater input so even a compressed run of zeroes stays small.
  Stream<List<int>> compressed() async* {
    await for (final chunk in patch.openRead()) {
      for (var i = 0; i < chunk.length; i += 1024) {
        yield chunk.sublist(i, (i + 1024).clamp(0, chunk.length));
      }
    }
  }

  final reader = _Reader(gzip.decoder.bind(compressed()), cancelled);
  final input = await base.open();
  try {
    final h = await reader.read(92);
    final header = ByteData.sublistView(h);
    _requireDelta(
      ascii.decode(h.sublist(0, 8)) == 'COREDEL1' &&
          header.getUint64(8, Endian.little) == baseSize &&
          header.getUint64(16, Endian.little) == targetSize &&
          'sha256:${Digest(h.sublist(24, 56))}' == baseDigest &&
          'sha256:${Digest(h.sublist(56, 88))}' == targetDigest,
    );
    final count = header.getUint32(88, Endian.little);
    _requireDelta(count > 0 && count <= 100000);
    Future<int> number() async =>
        ByteData.sublistView(await reader.read(8)).getUint64(0, Endian.little);
    await output.create(exclusive: true);
    final out = await output.open(mode: FileMode.writeOnly);
    var remaining = targetSize;
    final hash = _Hash();
    final sink = sha256.startChunkedConversion(hash);
    try {
      for (var i = 0; i < count; i++) {
        final op = (await reader.read(1)).single;
        _requireDelta(op == 0 || op == 1);
        final offset = op == 0 ? await number() : 0;
        var length = await number();
        _requireDelta(
          length > 0 &&
              length <= remaining &&
              (op != 0 || (offset >= 0 && offset <= baseSize - length)),
        );
        remaining -= length;
        if (op == 0) await input.setPosition(offset);
        while (length > 0) {
          if (cancelled()) throw StateError('Installation cancelled.');
          final n = length.clamp(1, 65536);
          final data = op == 0 ? await input.read(n) : await reader.read(n);
          _requireDelta(data.length == n);
          sink.add(data);
          await out.writeFrom(data);
          length -= n;
        }
      }
      _requireDelta(
        remaining == 0 && (await reader.read(1, allowEnd: true)).isEmpty,
      );
      await out.flush();
    } finally {
      sink.close();
      await out.close();
    }
    _requireDelta(hash.value == targetDigest);
  } finally {
    await input.close();
    await reader.input.cancel();
  }
}

sealed class LinuxDelta {
  String get projectId;
  String get baseVersion;
  String get targetVersion;
  bool get development;
  Future<Map<String, String>> stage({
    required File patch,
    required Directory target,
    required File Function(String) source,
    required Map receipt,
    required String executable,
    required bool Function() cancelled,
  });
}

class EosDelta extends LinuxDelta {
  @override
  String get projectId => 'elemental';
  @override
  bool get development => true;
  EosDelta(
    this.manifest,
    this.readme,
    this.baseVersion,
    this.targetVersion, {
    this.credits = const {},
  });
  final Map<String, File> credits;
  static const allowedCredits = {
    'Asset Credits.txt': 'Asset-Credits.txt',
    'Audio-Credits.txt': 'Audio-Credits.txt',
  };
  static const creditsLimit = 256 * 1024;
  final Map manifest;
  final File readme;
  @override
  final String baseVersion, targetVersion;
  static String folder(String version) =>
      'Elemental-Crossing-v${version.endsWith('.0') ? version.substring(0, version.length - 2) : version}-Linux';
  static const kept = {
    'elemental',
    'Asset Credits.txt',
    'Audio-Credits.txt',
    'BOSS-DESIGN-NOTES.md',
    'LICENSE',
    'TRAVELER-CREDITS.txt',
  };

  @override
  Future<Map<String, String>> stage({
    required File patch,
    required Directory target,
    required File Function(String) source,
    required Map receipt,
    required String executable,
    required bool Function() cancelled,
  }) async {
    final old = folder(baseVersion), next = folder(targetVersion);
    _requireDelta(
      receipt['executable'] == '$old/elemental' &&
          executable == '$next/elemental',
    );
    final linux = manifest['platforms']['linux'] as Map;
    final unchanged = linux['unchanged'] as List;
    final same = {...kept};
    _requireDelta(
      credits.keys.every(allowedCredits.containsKey) &&
          credits.length == (linux['replacements'] as List? ?? []).length,
    );
    same.removeAll(credits.keys);
    final all = {...same, 'launch.sh'};
    _requireDelta(
      unchanged.length == all.length &&
          all.containsAll(unchanged.map((x) => x['path'])) &&
          unchanged.map((x) => x['path']).toSet().length == all.length,
    );
    const pack = 'elemental.pck', notes = 'ELEMENTAL-LAB.md';
    final files = receipt['files'] as Map;
    _requireDelta(files.length == kept.length + 2);
    final result = <String, String>{};
    final dir = Directory('${target.path}/$next');
    await dir.create(recursive: true);
    Future<File> checked(String name, Map spec, {File? local}) async {
      final f = local ?? source('$old/$name');
      _requireDelta(
        FileSystemEntity.typeSync(f.path, followLinks: false) ==
            FileSystemEntityType.file,
      );
      _requireDelta(
        spec['path'] == name &&
            spec['size'] is int &&
            spec['size'] > 0 &&
            spec['size'] <= 512 * _mib &&
            await f.length() == spec['size'] &&
            (local != null || files['$old/$name'] == spec['digest']),
      );
      return f;
    }

    Future<void> copy(String name, Map spec, {File? local}) async {
      if (cancelled()) throw StateError('Installation cancelled.');
      final f = await checked(name, spec, local: local);
      final out = await f.copy('${dir.path}/$name');
      final hash = 'sha256:${await sha256.bind(out.openRead()).single}';
      _requireDelta(hash == spec['digest']);
      result['$next/$name'] = hash;
    }

    // launch.sh is never extracted by Core, including on a full install.
    for (final name in same) {
      await copy(name, unchanged.singleWhere((m) => m['path'] == name));
    }
    for (final entry in credits.entries) {
      final creditsName = entry.key, file = entry.value;
      final row =
          (linux['replacements'] as List).singleWhere(
                (r) => r['base']['path'] == creditsName,
              )
              as Map;
      final before = row['base'] as Map;
      final after = row['target'] as Map;
      final original = await checked(creditsName, before);
      _requireDelta(
        'sha256:${await sha256.bind(original.openRead()).single}' ==
            before['digest'],
      );
      final replacement = await checked(creditsName, after, local: file);
      _requireDelta(after['size'] <= creditsLimit);
      final data = await replacement
          .openRead(0, after['size'])
          .fold<BytesBuilder>(BytesBuilder(), (out, chunk) => out..add(chunk));
      final bytes = data.takeBytes();
      final digest = 'sha256:${sha256.convert(bytes)}';
      _requireDelta(
        bytes.length == after['size'] &&
            digest == after['digest'] &&
            !utf8.decode(bytes).contains('\x00'),
      );
      // Create a fresh data file. Never inherit mode bits from the cache.
      final out = File('${dir.path}/$creditsName');
      await out.create(exclusive: true);
      await out.writeAsBytes(bytes);
      _requireDelta(((await out.stat()).mode & 0x49) == 0);
      result['$next/$creditsName'] = digest;
    }
    final oldNotes = await checked(notes, linux['base_readme']);
    _requireDelta(
      'sha256:${await sha256.bind(oldNotes.openRead()).single}' ==
          linux['base_readme']['digest'],
    );
    await copy(notes, manifest['readme'], local: readme);
    final before = manifest['base_pck'], after = manifest['target_pck'];
    _requireDelta(after['path'] == pack);
    await reconstructPack(
      base: await checked(pack, before),
      patch: patch,
      output: File('${dir.path}/$pack'),
      baseSize: before['size'],
      targetSize: after['size'],
      baseDigest: before['digest'],
      targetDigest: after['digest'],
      cancelled: cancelled,
    );
    result['$next/$pack'] = after['digest'];
    return result;
  }
}

/// File membership comes from the verified installation. A patch may change
/// data, never the executable, name a new file or redirect an existing one.
final class FileDelta extends LinuxDelta {
  FileDelta(
    this.projectId,
    this.development,
    this.baseVersion,
    this.targetVersion,
    this.baseDigest,
    this.archiveDigest,
    this.rows,
    this.patches,
  );
  @override
  final String projectId;
  @override
  final bool development;
  @override
  final String baseVersion, targetVersion;
  final String baseDigest, archiveDigest;
  final List<Map> rows;
  final Map<String, File> patches;

  @override
  Future<Map<String, String>> stage({
    required File patch,
    required Directory target,
    required File Function(String) source,
    required Map receipt,
    required String executable,
    required bool Function() cancelled,
  }) async {
    final inventory = receipt['files'] as Map;
    _requireDelta(
      receipt['digest'] == baseDigest &&
          receipt['executable'] == executable &&
          inventory.length == rows.length,
    );
    final hashes = <String, String>{};
    for (final row in rows) {
      if (cancelled()) throw StateError('Installation cancelled.');
      final path = row['path'] as String;
      checkGamePath(path);
      final before = row['base'], after = row['target'];
      _requireDelta(
        !hashes.containsKey(path) && inventory[path] == before['digest'],
      );
      final old = source(path);
      _requireDelta(await old.length() == before['size']);
      final output = File('${target.path}/$path');
      await output.parent.create(recursive: true);
      final delta = patches[path];
      if (delta == null) {
        _requireDelta(
          before['size'] == after['size'] &&
              before['digest'] == after['digest'],
        );
        await old.copy(output.path);
        _requireDelta(
          'sha256:${await sha256.bind(output.openRead()).single}' ==
              after['digest'],
        );
      } else {
        _requireDelta(path != executable);
        await reconstructPack(
          base: old,
          patch: delta,
          output: output,
          baseSize: before['size'],
          targetSize: after['size'],
          baseDigest: before['digest'],
          targetDigest: after['digest'],
          cancelled: cancelled,
        );
      }
      hashes[path] = after['digest'];
    }
    return hashes;
  }
}

/// Build every intermediate version inside the store's private staging
/// directory. Only the last result can receive a receipt or become current.
final class EosDeltaChain extends LinuxDelta {
  EosDeltaChain(this.steps);
  static const maxSteps = 4;
  final List<({File patch, EosDelta delta})> steps;
  @override
  String get projectId => 'elemental';
  @override
  bool get development => true;
  @override
  String get baseVersion => steps.first.delta.baseVersion;
  @override
  String get targetVersion => steps.last.delta.targetVersion;

  @override
  Future<Map<String, String>> stage({
    required File patch,
    required Directory target,
    required File Function(String) source,
    required Map receipt,
    required String executable,
    required bool Function() cancelled,
  }) async {
    _requireDelta(
      steps.length >= 2 &&
          steps.length <= maxSteps &&
          steps.last.patch.path == patch.path &&
          receipt['dev'] == true,
    );
    var previous = receipt;
    var input = source;
    Directory? scratch;
    for (final (index, step) in steps.indexed) {
      final d = step.delta;
      _requireDelta(
        d.baseVersion == previous['version'] &&
            RegExp(r'^\d{1,6}\.\d{1,6}\.\d{1,6}$').hasMatch(d.targetVersion),
      );
      final last = index == steps.length - 1;
      final output = last ? target : await target.parent.createTemp('step-');
      final folder = EosDelta.folder(d.targetVersion);
      final runner = '$folder/elemental';
      _requireDelta(!last || runner == executable);
      final files = await d.stage(
        patch: step.patch,
        target: output,
        source: input,
        receipt: previous,
        executable: runner,
        cancelled: cancelled,
      );
      await scratch?.delete(recursive: true);
      if (last) return files;
      scratch = output;
      previous = {
        'files': files,
        'version': d.targetVersion,
        'executable': runner,
      };
      input = (path) {
        checkGamePath(path);
        _requireDelta(
          files.containsKey(path) &&
              FileSystemEntity.typeSync(
                    '${output.path}/$folder',
                    followLinks: false,
                  ) ==
                  FileSystemEntityType.directory,
        );
        return File('${output.path}/$path');
      };
    }
    throw const FormatException('Incomplete game update.');
  }
}
