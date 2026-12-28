import 'dart:io' show Directory;
import 'package:core_app/platform/linux_store.dart';
import 'package:core_app/data/lan_target.dart';
import 'package:core_app/main.dart';
import 'package:core_app/domain/project.dart';
import 'package:core_app/data/linux_game.dart';
import 'package:core_app/platform/catalog_link.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:core_app/data/windows_games.dart';

import 'widget_test.dart' show library, AndroidTestDevice;
import 'package:material_ui/material_ui.dart';

class _Unsupported extends Phone {
  @override
  Future<List<String>> supportedAbis() async => ['riscv64'];
}

class Phone extends AndroidTestDevice {
  String? version;
  String? digest;
  @override
  Future<Map<String, dynamic>> status(String id, String? pkg) async => {
    'phase': 'none',
    if (id == 'tipstroke.dev' && version != null) ...{
      'version': version,
      'identity': 'same',
    },
  };
  @override
  Future<String?> installedDigest(String packageId, String identity) async =>
      digest;
}

Future<bool> approve(String id, Permission p, Item item, String? v) async =>
    true;
void main() {
  testWidgets(
    'Windows exposes a closed Devices session, with no legacy listener',
    (t) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      try {
        final lib = (await t.runAsync(() => library()))!;
        addTearDown(lib.dispose);
        expect(lib.device.windows, isTrue);
        final games = WindowsGames(lib);
        addTearDown(games.dispose);
        await expectLater(
          games.target(Item.tipstroke, approve),
          throwsStateError,
        );
        // The Windows library initially selects the available Development
        // build. Explicit Stable must still block Development peer offers.
        final shadow = lib.projects.singleWhere(
          (p) => p.id == 'shadow-strike-arena',
        );
        await lib.rememberChannel(shadow, false);
        await expectLater(games.target(Item.shadow, approve), throwsStateError);
        await t.pumpWidget(CoreApp(library: lib));
        await t.pumpAndSettle();
        await t.tap(find.text('Devices'));
        await t.pumpAndSettle();
        expect(find.text('LAN off'), findsOneWidget);
        expect(find.text('Enable trusted devices'), findsOneWidget);
        expect(find.text('Receive once'), findsNothing);
        expect(
          find.textContaining('Windows previews are unsigned'),
          findsOneWidget,
        );
        await t.tap(find.text('Library'));
        await t.pumpAndSettle();
        expect(find.text('LAN off'), findsNothing);
        await t.pumpWidget(const SizedBox.shrink());
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );
  testWidgets('Phone enters symmetric session off and can back out', (t) async {
    t.view.physicalSize = const Size(360, 720);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final phone = Phone();
    final lib = (await t.runAsync(() => library(device: phone)))!;
    addTearDown(lib.dispose);
    await t.pumpWidget(CoreApp(library: lib));
    await t.pumpAndSettle();
    await t.tap(find.text('Devices'));
    await t.pumpAndSettle();
    await t.tap(find.text('Pair phone, tablet or Deck'));
    await t.pumpAndSettle();
    expect(find.text('LAN off'), findsOneWidget);
    expect(find.text('Enable trusted devices'), findsOneWidget);
    expect(find.text('Receive once'), findsNothing);
    await t.pageBack();
    await t.pumpAndSettle();
    expect(find.text('Manage a Deck'), findsOneWidget);
    expect(phone.downloadedApks, isEmpty);
    await t.pumpWidget(const SizedBox.shrink());
  });
  test(
    'Android uses the catalog, refuses downgrade and hands off only the verified APK',
    () async {
      final phone = Phone();
      final lib = await library(device: phone);
      addTearDown(lib.dispose);
      final digest = 'sha256:${'1' * 64}';
      lib.states['tipstroke']!.releases = [
        Release({
          'tag_name': 'dev',
          'prerelease': true,
          'name': 'TipStroke 0.1.3-dev.220551839',
          'assets': [
            {
              'name': 'TipStroke-dev.apk',
              'id': 123,
              'url':
                  'https://api.github.com/repos/khonager/TipStroke/releases/assets/123',
              'size': 123,
              'digest': digest,
              'browser_download_url':
                  'https://github.com/khonager/TipStroke/releases/download/dev/TipStroke-dev.apk',
            },
          ],
        }),
      ];
      final a = androidTarget(lib, approve);
      final install = await a.inspect(Item.tipstroke);
      expect(install.upgrade, '0.1.3-dev.220551839');
      final asset =
          lib.states['tipstroke']!.releases.first.json['assets'].first as Map;
      final other = await library(device: _Unsupported());
      addTearDown(other.dispose);
      other.states['tipstroke']!.releases = lib.states['tipstroke']!.releases;
      expect(
        (await androidTarget(other, approve).inspect(Item.tipstroke)).upgrade,
        isNull,
      );
      final tip = lib.projects.singleWhere((p) => p.id == 'tipstroke');
      await lib.rememberChannel(tip, false);
      expect((await a.inspect(Item.tipstroke)).upgrade, isNull);
      await lib.rememberChannel(tip, true);
      await lib.setAutoUpdate(tip, false, true);
      expect((await a.inspect(Item.tipstroke)).upgrade, isNull);
      await lib.setAutoUpdate(tip, false, false);
      var checks = 0;
      await expectLater(
        a.execute(Permission.install, Item.tipstroke, install, () async {
          // Roll the metadata precisely at the final asynchronous grant check.
          if (++checks == 2) asset['size'] = 999;
          return true;
        }),
        throwsStateError,
      );
      expect(checks, 2);
      expect(phone.downloadedApks, isEmpty);
      asset['size'] = 123;
      final url = asset['url'];
      asset['url'] = 'https://example.invalid/asset';
      expect((await a.inspect(Item.tipstroke)).upgrade, isNull);
      asset['url'] = url;
      await lib.preferences.setBool('autoUpdate.pending.tipstroke.dev', true);
      expect((await a.inspect(Item.tipstroke)).upgrade, isNull);
      await lib.preferences.setBool('autoUpdate.pending.tipstroke.dev', false);
      await expectLater(a.inspect(Item.elemental), throwsStateError);
      expect(
        await a.execute(
          Permission.install,
          Item.tipstroke,
          install,
          () async => true,
        ),
        Receipt.queued,
      );
      expect(phone.downloadedPackage, 'dev.tipstroke.app');
      phone.version = '0.1.3-dev.220551838';
      final update = await a.inspect(Item.tipstroke);
      expect(update.upgrade, install.upgrade);
      await expectLater(
        a.execute(Permission.update, Item.tipstroke, update, () async => false),
        throwsStateError,
      );
      phone.version = '0.1.3-dev.220551840';
      expect((await a.inspect(Item.tipstroke)).upgrade, isNull);
      expect((await a.inspect(Item.tipstroke)).launchable, false);
      phone.version = install.upgrade;
      phone.digest = digest;
      final same = await a.inspect(Item.tipstroke);
      phone.version = '0.1.3-dev.220551840';
      await expectLater(
        a.execute(Permission.launch, Item.tipstroke, same, () async => true),
        throwsStateError,
      );
      expect(phone.launchedPackages, isEmpty);
      phone.version = install.upgrade;
      expect(
        await a.execute(
          Permission.launch,
          Item.tipstroke,
          same,
          () async => true,
        ),
        Receipt.launchRequested,
      );
      expect(phone.launchedPackages, ['dev.tipstroke.app']);
      expect(phone.uninstalledPackages, isEmpty);
    },
  );
  test('Linux refuses wrong item, changed channel and busy target', () async {
    final lib = await library();
    addTearDown(lib.dispose);
    final game = LinuxGame(
      lib,
      lib.projects.singleWhere((p) => p.id == 'elemental'),
      store: LinuxStore(dataHome: Directory.systemTemp.path),
    );
    addTearDown(game.dispose);
    game.dev = true;
    if (!LinuxStore.supported) {
      expect(() => deckTarget(game, approve), throwsStateError);
      return;
    }
    final t = deckTarget(game, approve);
    await expectLater(t.inspect(Item.tipstroke), throwsStateError);
    game.checking = true;
    await expectLater(t.inspect(Item.elemental), throwsStateError);
    game.checking = false;
    game.dev = false;
    await expectLater(t.inspect(Item.elemental), throwsStateError);
  });
}
