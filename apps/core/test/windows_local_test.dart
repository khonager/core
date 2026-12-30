import 'package:core_app/data/game_catalog.dart';
import 'dart:convert';
import 'dart:io';

import 'package:core_app/data/github.dart';
import 'package:core_app/data/library.dart';
import 'package:core_app/data/windows_games.dart';
import 'package:core_app/domain/project.dart';
import 'package:core_app/platform/catalog_link.dart' show Item;
import 'package:core_app/platform/device.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Windows extends Device {
  @override
  bool get windows => true;
  @override
  bool get windowsX64 => x64;
  bool x64 = true;
  @override
  bool get linux => false;
  @override
  bool get android => false;
}

// Exercise the normal (no test profile) gate without touching a host folder.
class _BeforeDisk extends WindowsGames {
  _BeforeDisk(super.library);

  @override
  Future<String?> installed(Item item) {
    throw UnsupportedError('Unexpected local file inspection');
  }
}

class _InstalledOdd extends WindowsGames {
  _InstalledOdd(super.library);
  @override
  Future<String?> installed(Item item) async => '1.6.0';
}

void main() {
  late Directory profile;
  late Library library;
  late WindowsGames games;
  late List<http.Request> requests;
  Project app(String id) => library.projects.singleWhere((p) => p.id == id);

  setUp(() async {
    profile = await Directory.systemTemp.createTemp('core-local-win-');
    addTearDown(() => profile.delete(recursive: true));
    requests = [];
    final client = MockClient((request) async {
      requests.add(request);
      return http.Response.bytes([80, 75, 3, 4], 200);
    });
    SharedPreferences.setMockInitialValues({});
    library = Library(
      extraGames: GameCatalog.extra(
        await SharedPreferences.getInstance(),
        client,
        File('assets/extra-v1.json').readAsStringSync(),
      ),
      windowsCatalog: WindowsCatalog(
        await SharedPreferences.getInstance(),
        client,
        File('assets/windows-v1.json').readAsStringSync(),
      ),
      preferences: await SharedPreferences.getInstance(),
      github: GitHub(client: client)..token = 'synthetic-test-only',
      device: _Windows(),
    );
    addTearDown(library.dispose);
    library.projects =
        (jsonDecode(File('assets/catalog.json').readAsStringSync()) as List)
            .cast<Map<String, dynamic>>()
            .map(Project.fromJson)
            .map((p) => p.windowsReleaseProject)
            .toList();
    games = WindowsGames(library, profile: profile);
    addTearDown(games.dispose);
  });

  test(
    'Pocket Parade desktop has its own history, no companion or peer actions',
    () async {
      final p = app('pocket-parade');
      expect(p.packageId, isNull);
      expect(p.gameDelivery!['androidPreview'], isNull);
      expect(p.distributionTag, 'pocket-parade-0.1.0-windows');
      expect(library.prefersDevelopment(p), isTrue);
      final offer = games.localOffer(p, true)!;
      expect(offer.assetId, 955973474);
      expect(
        offer.publicDownload.toString(),
        '${p.githubUrl}/releases/download/pocket-parade-0.1.0-windows/PocketParade-0.1.0-Windows-x86_64.zip',
      );
      expect(games.localOffer(p, false), isNull);
      await expectLater(
        games.target(Item.pocket, (a, b, c, d) async => true),
        throwsStateError,
      );
      final spec = p.gameDelivery!['windowsX64'] as Map;
      for (final field in ['tag', 'name', 'id', 'size', 'sha', 'digest']) {
        final old = spec[field];
        spec[field] = old is int ? old + 1 : 'invalid';
        expect(games.localOffer(p, true), isNull, reason: field);
        spec[field] = old;
      }
      expect(requests, isEmpty);
    },
  );

  test('local pins stay on their own channels without extending LAN', () {
    Set<String> offers(bool dev) => {
      for (final p in library.projects)
        if (WindowsGames.offer(p, dev) != null) p.id,
    };
    expect(offers(false), {'odd-shift'});
    expect(offers(true), {
      'odd-shift',
      'shadow-strike-arena',
      'pocket-parade',
      'elemental',
      'tipstroke',
      'riverfold-currents',
    });
    expect(windowsTitles.keys.toSet(), {Item.odd, Item.shadow});
    final odd = app('odd-shift');
    odd.gameDelivery!['windowsX64']['digest'] = 'sha256:${'0' * 64}';
    expect(WindowsGames.offer(odd, false), isNull);
    expect(WindowsGames.offer(odd, true), isNull);
  });

  test(
    'paired Windows rechecks the exact release after local selection',
    () async {
      final service = _InstalledOdd(library);
      addTearDown(service.dispose);
      final p = app('odd-shift');
      final spec = p.gameDelivery!['windowsX64'];
      final target = await service.target(Item.odd, (a, b, c, d) async => true);
      expect(target.development, isFalse);
      expect((await target.inspect(Item.odd)).installed, '1.6.0');
      for (final field in ['size', 'id']) {
        final original = spec[field] as int;
        spec[field] = original + 1;
        await expectLater(target.inspect(Item.odd), throwsStateError);
        spec[field] = original;
      }
      await library.rememberChannel(p, true);
      await expectLater(target.inspect(Item.odd), throwsStateError);
      expect(requests, isEmpty);
      expect(profile.listSync(), isEmpty);
    },
  );

  test('unsupported Windows ABI stops before files or network', () async {
    (library.device as _Windows).x64 = false;
    final game = app('odd-shift');
    final native = _BeforeDisk(library);
    addTearDown(native.dispose);
    await expectLater(native.installLocal(game), throwsStateError);
    await expectLater(
      native.target(Item.odd, (a, b, c, d) async => true),
      throwsStateError,
    );
    await expectLater(games.launchLocal(game, '1.6.0'), throwsStateError);
    expect(requests, isEmpty);
    expect(profile.listSync(), isEmpty);
  });

  test(
    'private Windows installation uses the exact authenticated asset, never a public link',
    () async {
      final p = app('riverfold-currents');
      library.github.token = null;
      await library.rememberChannel(p, true);
      await expectLater(games.installLocal(p), throwsStateError);
      expect(requests, isEmpty);
      library.github.token = 'fixture';
      await games.installLocal(p);
      expect(
        requests.single.url.toString(),
        'https://api.github.com/repos/khonager/Riverfold/releases/assets/945215625',
      );
      expect(requests.single.headers['Authorization'], 'Bearer fixture');
      expect(await games.installed(Item.currents), isNull);
      expect(windowsTitles.containsKey(Item.currents), false);
    },
  );

  test('Odd Shift Development is opt-in and cannot be used on Stable', () async {
    final p = app('odd-shift');
    expect(library.prefersDevelopment(p), false);
    final stable = games.localOffer(p, false)!;
    final dev = games.localOffer(p, true)!;
    expect(stable.version, '1.6.0');
    expect(stable.dev, isFalse);
    expect(dev.version, '1.7.0-dev.1');
    expect(dev.dev, isTrue);
    expect(dev.assetId, 968985720);
    expect(dev.sha, '78d5753e0523ad93d5e36a8348328c41436e5bd0');
    expect(
      dev.digest,
      'sha256:8d2523d7e3b0161b62ca9f61b532e6acab1a0c5c57344a946ca2a1ee62e0f7a4',
    );
    expect(
      dev.publicDownload.toString(),
      'https://github.com/khonager/core/releases/download/odd-shift-1.7.0-dev.1/OddShift-1.7.0-dev.1-Windows-x86_64.zip',
    );
    await expectLater(games.installLocal(p, approved: dev), throwsStateError);
    await library.rememberChannel(p, true);
    await expectLater(
      games.installLocal(p, approved: stable),
      throwsStateError,
    );
    expect(requests, isEmpty);
    await games.installLocal(p, approved: dev);
    expect(requests.single.url, dev.publicDownload);
    expect(requests.single.headers['authorization'], isNull);
    expect(games.status, contains('Previous files kept'));
    expect(await games.installed(Item.odd), isNull);
  });

  test('truncated public ZIP leaves saved data intact', () async {
    final save = await File('${profile.path}/save.txt').writeAsString('test');
    for (final p in library.projects) {
      final item = WindowsGames.localItem(p);
      if (item == null || item == Item.gram || item == Item.currents) continue;
      final dev = item != Item.odd;
      await library.rememberChannel(p, dev);
      final offer = games.localOffer(p, dev)!;
      await games.installLocal(p);
      expect(requests.last.url, offer.publicDownload);
      expect(games.status, contains('Previous files kept'));
      expect(games.busy, isFalse);
      expect(await games.installed(item), isNull);
    }
    expect(requests, hasLength(10));
    expect(
      requests.where(
        (r) => r.url.path.contains('/dev-windows-424-1-desktop-1/'),
      ),
      hasLength(1),
    );
    expect(requests.any((r) => r.headers['authorization'] != null), isFalse);
    expect(await save.readAsString(), 'test');
  });

  test('unexpected files block updates before any download', () async {
    final root = '${profile.path}/CoreManagedGames';
    for (final (id, dir) in [
      ('odd-shift', 'OddShift-1.5.0/OddShift-Windows'),
      ('tipstroke', 'TipStroke-0.1.2-preview.1'),
    ]) {
      final p = app(id);
      await library.rememberChannel(p, id == 'tipstroke');
      final file = File('$root/$dir/unexpected.dll');
      await file.create(recursive: true);
      final item = WindowsGames.localItem(p)!;
      await expectLater(games.installed(item), throwsStateError);
      await expectLater(games.installLocal(p), throwsStateError);
      expect(await file.exists(), isTrue);
    }
    expect(requests, isEmpty);
  });
}
