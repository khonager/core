import 'dart:convert';

import 'package:core_app/domain/shadow_runtime.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const id = 'shadow-strike-arena';
  const version = '0.6.0';
  const digest =
      'sha256:9d3100d7a60a0830458041ecc35b172ff1edc620ddea5c43117b8ad99e758588';
  const base = ['ShadowStrikeArena-Linux/ShadowStrikeArena.pck'];
  const runner = 'ShadowStrikeArena-Linux/ShadowStrikeArena.x86_64';
  const files = ShadowRuntime.inventory;

  test('Linux 0.6.0 uses the reviewed 16-file release and no other paths', () {
    // Independent SHA-256 of the sorted path and digest lines from the
    // published tarball, including the runner and both license notices.
    final paths = files.keys.toList()..sort();
    final lines = paths.map((p) => '$p\t${files[p]}\n').join();
    expect(
      sha256.convert(utf8.encode(lines)).toString(),
      '53c55b744bc8e5272626456b37ec29fea7fe0c61fe7d63b85a5e3bd8d22d0147',
    );
    final required = ShadowRuntime.requiredFiles(id, version, digest, base);
    expect(required, hasLength(15));
    expect(required, isNot(contains(runner)));
    expect([runner, ...required], unorderedEquals(paths));
    expect(() => required.add('foreign.so'), throwsUnsupportedError);
    expect(
      ShadowRuntime.requiredFiles(id, version, digest, required),
      orderedEquals(required),
    );
    ShadowRuntime.verify(id, version, digest, files, entryPoint: runner);
  });

  test('0.6.1 requires the exact new files and preserves 0.6.0 receipts', () {
    const hash = ShadowRuntime.pixelArchive;
    final updated = ShadowRuntime.pixelInventory;
    final paths = updated.keys.toList()..sort();
    final lines = paths.map((p) => '$p\t${updated[p]}\n').join();
    expect(
      sha256.convert(utf8.encode(lines)).toString(),
      '2add4fcbc7a54bf8ea42e7fa421cb23c361d840ddd74bf872e4023452f28ed95',
    );
    expect(
      ShadowRuntime.requiredFiles(id, '0.6.1', hash, base),
      unorderedEquals(paths.where((p) => p != runner)),
    );
    ShadowRuntime.verify(id, '0.6.1', hash, updated);
    for (final path in paths) {
      expect(
        () =>
            ShadowRuntime.verify(id, '0.6.1', hash, {...updated}..remove(path)),
        throwsFormatException,
      );
    }
    for (final (v, d, contents) in [
      (version, digest, updated),
      ('0.6.1', hash, files),
      ('0.6.1', digest, files),
      (version, hash, updated),
      ('0.6.2', hash, updated),
    ]) {
      expect(
        () => ShadowRuntime.verify(id, v, d, contents),
        throwsFormatException,
      );
    }
  });

  test('Wrong identity never unlocks the pinned archive or a replacement', () {
    for (final (project, release, hash) in [
      ('another-game', version, digest),
      (id, '0.5.10', digest),
      (id, '0.6.1', digest),
      (id, version, 'sha256:${'0' * 64}'),
      (id, version, digest.substring(7)),
    ]) {
      expect(
        () => ShadowRuntime.requiredFiles(project, release, hash, base),
        throwsFormatException,
      );
      expect(
        () => ShadowRuntime.verify(project, release, hash, files),
        throwsFormatException,
      );
    }
    expect(
      () => ShadowRuntime.requiredFiles(id, version, digest, [
        ...base,
        'ShadowStrikeArena-Linux/purr/extra.so',
      ]),
      throwsFormatException,
    );
  });

  test('Every missing, changed, extra or redirected member is rejected', () {
    void reject(Map<String, String> candidate) {
      expect(
        () => ShadowRuntime.verify(id, version, digest, candidate),
        throwsFormatException,
      );
    }

    for (final path in files.keys) {
      reject({...files}..remove(path));
      reject({...files, path: 'sha256:${'0' * 64}'});
      final renamed = {...files}..remove(path);
      reject({...renamed, '$path.copy': files[path]!});
    }
    reject({...files, 'ShadowStrikeArena-Linux/extra.md': files[runner]!});
    expect(
      () => ShadowRuntime.verify(
        id,
        version,
        digest,
        files,
        entryPoint: 'ShadowStrikeArena-Linux/purr/game.so',
      ),
      throwsFormatException,
    );
  });

  test('Protocol 9 rejects the previous inventory and archive', () {
    const pin = ShadowRuntime.protocol9Archive;
    ShadowRuntime.verify(id, '0.6.2', pin, ShadowRuntime.protocol9Inventory);
    expect(
      () =>
          ShadowRuntime.verify(id, '0.6.2', pin, ShadowRuntime.pixelInventory),
      throwsFormatException,
    );
    expect(
      () => ShadowRuntime.verify(
        id,
        '0.6.2',
        ShadowRuntime.pixelArchive,
        ShadowRuntime.pixelInventory,
      ),
      throwsFormatException,
    );
  });

  test('Protocol 10 rejects the previous inventory and archive', () {
    const pin = ShadowRuntime.protocol10Archive;
    ShadowRuntime.verify(id, '0.6.3', pin, ShadowRuntime.protocol10Inventory);
    expect(
      () => ShadowRuntime.verify(
        id,
        '0.6.3',
        pin,
        ShadowRuntime.protocol9Inventory,
      ),
      throwsFormatException,
    );
    expect(
      () => ShadowRuntime.verify(
        id,
        '0.6.3',
        ShadowRuntime.protocol9Archive,
        ShadowRuntime.protocol9Inventory,
      ),
      throwsFormatException,
    );
  });

  test('Protocol 11 rejects the previous inventory and archive', () {
    const pin = ShadowRuntime.protocol11Archive;
    ShadowRuntime.verify(id, '0.6.4', pin, ShadowRuntime.protocol11Inventory);
    expect(
      () => ShadowRuntime.verify(
        id,
        '0.6.4',
        pin,
        ShadowRuntime.protocol10Inventory,
      ),
      throwsFormatException,
    );
    expect(
      () => ShadowRuntime.verify(
        id,
        '0.6.4',
        ShadowRuntime.protocol10Archive,
        ShadowRuntime.protocol10Inventory,
      ),
      throwsFormatException,
    );
  });

  test('Protocol 12 rejects the previous inventory and archive', () {
    const pin = ShadowRuntime.protocol12Archive;
    ShadowRuntime.verify(id, '0.6.5', pin, ShadowRuntime.protocol12Inventory);
    expect(
      () => ShadowRuntime.verify(
        id,
        '0.6.5',
        pin,
        ShadowRuntime.protocol11Inventory,
      ),
      throwsFormatException,
    );
    expect(
      () => ShadowRuntime.verify(
        id,
        '0.6.5',
        ShadowRuntime.protocol11Archive,
        ShadowRuntime.protocol11Inventory,
      ),
      throwsFormatException,
    );
  });

  test('Protocol 13 rejects the previous inventory and archive', () {
    const pin = ShadowRuntime.protocol13Archive;
    ShadowRuntime.verify(id, '0.6.6', pin, ShadowRuntime.protocol13Inventory);
    expect(
      () => ShadowRuntime.verify(
        id,
        '0.6.6',
        pin,
        ShadowRuntime.protocol12Inventory,
      ),
      throwsFormatException,
    );
    expect(
      () => ShadowRuntime.verify(
        id,
        '0.6.6',
        ShadowRuntime.protocol12Archive,
        ShadowRuntime.protocol12Inventory,
      ),
      throwsFormatException,
    );
  });

  test('Protocol 14 rejects the previous inventory and archive', () {
    const pin = ShadowRuntime.protocol14Archive;
    ShadowRuntime.verify(id, '0.6.7', pin, ShadowRuntime.protocol14Inventory);
    expect(
      () => ShadowRuntime.verify(
        id,
        '0.6.7',
        pin,
        ShadowRuntime.protocol13Inventory,
      ),
      throwsFormatException,
    );
    expect(
      () => ShadowRuntime.verify(
        id,
        '0.6.7',
        ShadowRuntime.protocol13Archive,
        ShadowRuntime.protocol13Inventory,
      ),
      throwsFormatException,
    );
  });

  test('Protocol 15 rejects the previous inventory and archive', () {
    const pin = ShadowRuntime.protocol15Archive;
    ShadowRuntime.verify(id, '0.6.8', pin, ShadowRuntime.protocol15Inventory);
    expect(
      () => ShadowRuntime.verify(
        id,
        '0.6.8',
        pin,
        ShadowRuntime.protocol14Inventory,
      ),
      throwsFormatException,
    );
    expect(
      () => ShadowRuntime.verify(
        id,
        '0.6.8',
        ShadowRuntime.protocol14Archive,
        ShadowRuntime.protocol14Inventory,
      ),
      throwsFormatException,
    );
  });

  test('Protocol 16 rejects the previous inventory and archive', () {
    const pin = ShadowRuntime.protocol16Archive;
    ShadowRuntime.verify(id, '0.6.9', pin, ShadowRuntime.protocol16Inventory);
    expect(
      () => ShadowRuntime.verify(
        id,
        '0.6.9',
        pin,
        ShadowRuntime.protocol15Inventory,
      ),
      throwsFormatException,
    );
    expect(
      () => ShadowRuntime.verify(
        id,
        '0.6.9',
        ShadowRuntime.protocol15Archive,
        ShadowRuntime.protocol15Inventory,
      ),
      throwsFormatException,
    );
  });

  test('Release 0.6.10 rejects the previous inventory and archive', () {
    const pin = ShadowRuntime.release610Archive;
    ShadowRuntime.verify(id, '0.6.10', pin, ShadowRuntime.release610Inventory);
    expect(
      () => ShadowRuntime.verify(
        id,
        '0.6.10',
        pin,
        ShadowRuntime.protocol16Inventory,
      ),
      throwsFormatException,
    );
    expect(
      () => ShadowRuntime.verify(
        id,
        '0.6.10',
        ShadowRuntime.protocol16Archive,
        ShadowRuntime.protocol16Inventory,
      ),
      throwsFormatException,
    );
  });

  test('Release 0.6.11 rejects the previous inventory and archive', () {
    const pin = ShadowRuntime.release611Archive;
    ShadowRuntime.verify(id, '0.6.11', pin, ShadowRuntime.release611Inventory);
    expect(
      () => ShadowRuntime.verify(
        id,
        '0.6.11',
        pin,
        ShadowRuntime.release610Inventory,
      ),
      throwsFormatException,
    );
    expect(
      () => ShadowRuntime.verify(
        id,
        '0.6.11',
        ShadowRuntime.release610Archive,
        ShadowRuntime.release610Inventory,
      ),
      throwsFormatException,
    );
  });

  test('Release 0.6.12 rejects the previous inventory and archive', () {
    const pin = ShadowRuntime.release612Archive;
    ShadowRuntime.verify(id, '0.6.12', pin, ShadowRuntime.release612Inventory);
    expect(
      () => ShadowRuntime.verify(
        id,
        '0.6.12',
        pin,
        ShadowRuntime.release611Inventory,
      ),
      throwsFormatException,
    );
    expect(
      () => ShadowRuntime.verify(
        id,
        '0.6.12',
        ShadowRuntime.release611Archive,
        ShadowRuntime.release611Inventory,
      ),
      throwsFormatException,
    );
  });

  test('Release 0.6.13 rejects the previous inventory and archive', () {
    const pin = ShadowRuntime.release613Archive;
    ShadowRuntime.verify(id, '0.6.13', pin, ShadowRuntime.release613Inventory);
    expect(
      () => ShadowRuntime.verify(
        id,
        '0.6.13',
        pin,
        ShadowRuntime.release612Inventory,
      ),
      throwsFormatException,
    );
    expect(
      () => ShadowRuntime.verify(
        id,
        '0.6.13',
        ShadowRuntime.release612Archive,
        ShadowRuntime.release612Inventory,
      ),
      throwsFormatException,
    );
  });

  test('Release 0.6.14 rejects the previous inventory and archive', () {
    const pin = ShadowRuntime.release614Archive;
    ShadowRuntime.verify(id, '0.6.14', pin, ShadowRuntime.release614Inventory);
    expect(
      () => ShadowRuntime.verify(
        id,
        '0.6.14',
        pin,
        ShadowRuntime.release613Inventory,
      ),
      throwsFormatException,
    );
    expect(
      () => ShadowRuntime.verify(
        id,
        '0.6.14',
        ShadowRuntime.release613Archive,
        ShadowRuntime.release613Inventory,
      ),
      throwsFormatException,
    );
  });

  test('Release 0.6.15 rejects the previous inventory and archive', () {
    const pin = ShadowRuntime.release615Archive;
    ShadowRuntime.verify(id, '0.6.15', pin, ShadowRuntime.release615Inventory);
    expect(
      () => ShadowRuntime.verify(
        id,
        '0.6.15',
        pin,
        ShadowRuntime.release614Inventory,
      ),
      throwsFormatException,
    );
    expect(
      () => ShadowRuntime.verify(
        id,
        '0.6.15',
        ShadowRuntime.release614Archive,
        ShadowRuntime.release614Inventory,
      ),
      throwsFormatException,
    );
  });

  test('Release 0.6.16 rejects the previous inventory and archive', () {
    const pin = ShadowRuntime.release616Archive;
    ShadowRuntime.verify(id, '0.6.16', pin, ShadowRuntime.release616Inventory);
    expect(
      () => ShadowRuntime.verify(
        id,
        '0.6.16',
        pin,
        ShadowRuntime.release615Inventory,
      ),
      throwsFormatException,
    );
    expect(
      () => ShadowRuntime.verify(
        id,
        '0.6.16',
        ShadowRuntime.release615Archive,
        ShadowRuntime.release615Inventory,
      ),
      throwsFormatException,
    );
  });

  test('Release 0.6.17 rejects the previous inventory and archive', () {
    const pin = ShadowRuntime.release617Archive;
    ShadowRuntime.verify(id, '0.6.17', pin, ShadowRuntime.release617Inventory);
    expect(
      () => ShadowRuntime.verify(
        id,
        '0.6.17',
        pin,
        ShadowRuntime.release616Inventory,
      ),
      throwsFormatException,
    );
    expect(
      () => ShadowRuntime.verify(
        id,
        '0.6.17',
        ShadowRuntime.release616Archive,
        ShadowRuntime.release616Inventory,
      ),
      throwsFormatException,
    );
  });

  test('Release 0.6.18 rejects the previous inventory and archive', () {
    const pin = ShadowRuntime.release618Archive;
    ShadowRuntime.verify(id, '0.6.18', pin, ShadowRuntime.release618Inventory);
    expect(
      () => ShadowRuntime.verify(
        id,
        '0.6.18',
        pin,
        ShadowRuntime.release617Inventory,
      ),
      throwsFormatException,
    );
    expect(
      () => ShadowRuntime.verify(
        id,
        '0.6.18',
        ShadowRuntime.release617Archive,
        ShadowRuntime.release617Inventory,
      ),
      throwsFormatException,
    );
  });

  test('Release 0.6.19 rejects the previous inventory and archive', () {
    const pin = ShadowRuntime.release619Archive;
    ShadowRuntime.verify(id, '0.6.19', pin, ShadowRuntime.release619Inventory);
    expect(
      () => ShadowRuntime.verify(
        id,
        '0.6.19',
        pin,
        ShadowRuntime.release618Inventory,
      ),
      throwsFormatException,
    );
    expect(
      () => ShadowRuntime.verify(
        id,
        '0.6.19',
        ShadowRuntime.release618Archive,
        ShadowRuntime.release618Inventory,
      ),
      throwsFormatException,
    );
  });

  test('Release 0.6.22 rejects the previous inventory and archive', () {
    const pin = ShadowRuntime.release622Archive;
    ShadowRuntime.verify(id, '0.6.22', pin, ShadowRuntime.release622Inventory);
    expect(
      () => ShadowRuntime.verify(
        id,
        '0.6.22',
        pin,
        ShadowRuntime.release619Inventory,
      ),
      throwsFormatException,
    );
    expect(
      () => ShadowRuntime.verify(
        id,
        '0.6.22',
        ShadowRuntime.release619Archive,
        ShadowRuntime.release619Inventory,
      ),
      throwsFormatException,
    );
  });

  test('Release 0.6.23 rejects the previous inventory and archive', () {
    const pin = ShadowRuntime.release623Archive;
    ShadowRuntime.verify(id, '0.6.23', pin, ShadowRuntime.release623Inventory);
    expect(
      () => ShadowRuntime.verify(
        id,
        '0.6.23',
        pin,
        ShadowRuntime.release622Inventory,
      ),
      throwsFormatException,
    );
    expect(
      () => ShadowRuntime.verify(
        id,
        '0.6.23',
        ShadowRuntime.release622Archive,
        ShadowRuntime.release622Inventory,
      ),
      throwsFormatException,
    );
  });

  test('Release 0.6.25 rejects the previous inventory and archive', () {
    const pin = ShadowRuntime.release625Archive;
    ShadowRuntime.verify(id, '0.6.25', pin, ShadowRuntime.release625Inventory);
    expect(
      () => ShadowRuntime.verify(
        id,
        '0.6.25',
        pin,
        ShadowRuntime.release623Inventory,
      ),
      throwsFormatException,
    );
    expect(
      () => ShadowRuntime.verify(
        id,
        '0.6.25',
        ShadowRuntime.release623Archive,
        ShadowRuntime.release623Inventory,
      ),
      throwsFormatException,
    );
  });

  test('Release 0.6.26 rejects the previous inventory and archive', () {
    const pin = ShadowRuntime.release626Archive;
    ShadowRuntime.verify(id, '0.6.26', pin, ShadowRuntime.release626Inventory);
    expect(
      () => ShadowRuntime.verify(
        id,
        '0.6.26',
        pin,
        ShadowRuntime.release625Inventory,
      ),
      throwsFormatException,
    );
    expect(
      () => ShadowRuntime.verify(
        id,
        '0.6.26',
        ShadowRuntime.release625Archive,
        ShadowRuntime.release625Inventory,
      ),
      throwsFormatException,
    );
  });

  test('Earlier Shadow Strike and unrelated games keep their requirements', () {
    for (final (project, release) in [(id, '0.5.10'), ('other', version)]) {
      const old =
          'sha256:a679d057f502332e7dc8c7068f0d14d1e7de15afb43adc98994c8819e5439064';
      expect(
        ShadowRuntime.requiredFiles(project, release, old, base),
        same(base),
      );
      ShadowRuntime.verify(project, release, old, {base.single: old});
    }
  });
}
