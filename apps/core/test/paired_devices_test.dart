import 'dart:convert';
import 'dart:async';
import 'package:core_app/data/paired_catalog.dart';
import 'dart:io';
import 'package:core_app/platform/direct_peer.dart';
import 'package:core_app/main.dart';
import 'widget_test.dart' show AndroidTestDevice, library;
import 'package:core_app/domain/project.dart';
import 'package:core_app/ui/paired_devices.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final project =
      (jsonDecode(File('assets/catalog.json').readAsStringSync()) as List)
          .cast<Map<String, dynamic>>()
          .map(Project.fromJson)
          .singleWhere((p) => p.id == 'elemental');
  testWidgets(
    'Android enters Devices from normal Core and leaves without listening',
    (t) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      FlutterSecureStorage.setMockInitialValues({});
      final phone = AndroidTestDevice();
      final lib = (await t.runAsync(() => library(device: phone)))!;
      addTearDown(lib.dispose);
      await t.pumpWidget(CoreApp(library: lib));
      await t.pumpAndSettle();
      expect(find.byType(PairedDevices), findsNothing);
      await t.tap(find.text('Devices'));
      await t.pumpAndSettle();
      expect(find.text('Manage a Deck'), findsOneWidget);
      expect(find.text('Receive on this Deck'), findsNothing);
      expect(find.text('Receive one request'), findsNothing);
      expect(
        await const FlutterSecureStorage().read(
          key: 'core.controller.identity.v1',
        ),
        isNull,
      );
      await t.tap(find.text('Manage a Deck'));
      await t.pumpAndSettle();
      expect(find.byType(SelectableText), findsOneWidget);
      await t.tap(find.text('Library'));
      await t.pumpAndSettle();
      expect(find.byType(PairedDevices), findsNothing);
      expect(phone.downloadedApks, isEmpty);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );
  test(
    'Saved Deck identity fails closed when locked and reloads in-process TLS keys',
    () async {
      await expectLater(
        PeerIdentity.load(
          deck: true,
          read: () async => throw StateError('locked'),
          save: (_) async => fail('unexpected write'),
        ),
        throwsStateError,
      );
      String? stored;
      final original = await PeerIdentity.load(
        deck: true,
        read: () async => stored,
        save: (v) async {
          stored = v;
        },
      );
      final restored = await PeerIdentity.load(
        deck: true,
        read: () async => stored,
        save: (_) async => fail('must not replace saved key'),
      );
      expect(restored.deckCode, original.deckCode);
      String? other;
      final controller = await PeerIdentity.load(
        deck: false,
        read: () async => other,
        save: (v) async {
          other = v;
        },
      );
      final ready = Completer<int>();
      final ip = InternetAddress.loopbackIPv4;
      final server = DirectPeer(restored, localTest: true).serve(
        address: ip,
        controller: await controller.controllerCode(),
        catalog: PairedCatalog(
          project: project,
          installed: (_) async => null,
          resolve: (_) async => null,
          granted: (op) => op == 'inventory',
        ),
        ready: ready.complete,
        confirm: () async => fail('inventory cannot install'),
        stillPaired: () async => true,
      );
      final result = await DirectPeer(
        controller,
        localTest: true,
      ).ask(ip, await ready.future, original.deckCode);
      expect(result['state'], 'online');
      expect(await server, result);
    },
  );
  test('direct route only accepts RFC1918 IPv4 literals', () {
    for (final ip in [
      '127.0.0.1',
      '::1',
      '172.32.0.1',
      '169.254.1.1',
      '0.0.0.0',
      '192.0.2.1',
      '::ffff:192.168.1.1',
    ]) {
      expect(lan(InternetAddress(ip)), false);
    }
    for (final ip in ['10.1.2.3', '172.16.1.3', '172.31.9.4', '192.168.1.10']) {
      expect(lan(InternetAddress(ip)), true);
    }
  });
  testWidgets('Deck grants default off, save independently, revoke', (t) async {
    t.view.physicalSize = const Size(1280, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    FlutterSecureStorage.setMockInitialValues({});
    const vault = FlutterSecureStorage();
    await t.pumpWidget(MaterialApp(home: PairedDevices(project: project)));
    await t.tap(find.text('Receive on this Deck'));
    for (int i = 0; i < 100; i++) {
      await t.pump(const Duration(milliseconds: 20));
      if (find.byType(LinearProgressIndicator).evaluate().isEmpty) break;
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
    }
    await t.pumpAndSettle();
    expect(find.textContaining('Cannot open'), findsNothing);
    expect(
      t
          .widgetList<SwitchListTile>(find.byType(SwitchListTile))
          .map((e) => e.value),
      [false, false, false],
    );
    await t.enterText(
      find.byType(TextField).last,
      base64Url.encode(List.filled(32, 2)),
    );
    await t.tap(find.text('Share installed EOS version'));
    await t.pumpAndSettle();
    await t.tap(find.text('Pair after comparing codes'));
    await t.pumpAndSettle();
    Future<Map> grant() async =>
        jsonDecode((await vault.read(key: 'core.peer.in.v1'))!);
    expect((await grant())['inventory'], true);
    expect((await grant())['update'], false);
    expect((await grant())['install'], false);
    await t.tap(find.text('Allow update requests'));
    await t.pumpAndSettle();
    expect((await grant())['update'], true);
    await t.ensureVisible(find.text('Forget device'));
    await t.pumpAndSettle();
    await t.tap(find.text('Forget device'));
    await t.pumpAndSettle();
    expect(await vault.read(key: 'core.peer.in.v1'), isNull);
    expect(await vault.read(key: 'core.deck.identity.v1'), isNull);
  }, skip: !Platform.isLinux);
  for (final size in [const Size(390, 844), const Size(1280, 800)]) {
    testWidgets(
      'opt-in controller, invalid key, persistence, offline, forget at $size',
      (t) async {
        t.view.physicalSize = size;
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        FlutterSecureStorage.setMockInitialValues({});
        Future<void> click(String label) async {
          final f = find.text(label);
          await t.ensureVisible(f);
          await t.pumpAndSettle();
          await t.tap(f);
          await t.pumpAndSettle();
        }

        Future<void> open() async {
          await t.pumpWidget(
            MaterialApp(home: PairedDevices(project: project)),
          );
          expect(find.text('Check installed version'), findsNothing);
          await click('Manage a Deck');
        }

        await open();
        expect(find.text('Offline • no active connection'), findsOneWidget);
        final own = t.widget<SelectableText>(find.byType(SelectableText)).data;
        expect(validCode(own!), true);
        await t.enterText(find.byType(TextField).last, 'bad');
        await click('Pair after comparing codes');
        expect(find.textContaining('complete public code'), findsOneWidget);
        final pin = base64Url.encode(List.filled(32, 1));
        await t.enterText(find.byType(TextField).last, pin);
        await click('Pair after comparing codes');
        expect(find.text('Forget device'), findsOneWidget);
        await t.pumpWidget(const SizedBox());
        await open();
        expect(find.text(own), findsOneWidget);
        expect(find.text(pin), findsOneWidget);
        await click('Check installed version');
        expect(find.textContaining('private IPv4'), findsOneWidget);
        await click('Forget device');
        expect(find.text('Check installed version'), findsNothing);
        expect(
          await const FlutterSecureStorage().read(key: 'core.peer.out.v1'),
          isNull,
        );
      },
    );
  }
}
