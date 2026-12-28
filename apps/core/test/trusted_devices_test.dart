import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:core_app/main.dart';
import 'package:core_app/platform/catalog_link.dart';
import 'package:core_app/platform/trusted_vault.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'widget_test.dart' show AndroidTestDevice, library;

void main() {
  Future<void> press(WidgetTester t, String text) async {
    final f = find.text(text);
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
  }

  for (final size in [const Size(360, 720), const Size(1280, 800)]) {
    testWidgets('Devices loads, edits and revokes peer with LAN off at $size', (
      t,
    ) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final phone = AndroidTestDevice();
      final lib = (await t.runAsync(
        () => library(device: phone, offline: true),
      ))!;
      addTearDown(lib.dispose);
      final data = <String, String>{};
      await t.runAsync(() async {
        final vault = TrustedVault((k) async => data[k], (k, v) async {
          data[k] = v!;
        });
        await vault.open();
        final other = await DeviceKeys.load(
          (_) async => nonce(),
          (_, _) async => throw StateError('unexpected write'),
        );
        await vault.remember(
          other.code,
          'Living room Deck',
          {Permission.status, Permission.update},
          {Item.tipstroke},
        );
        vault.close();
      });
      FlutterSecureStorage.setMockInitialValues(data);
      await t.pumpWidget(CoreApp(library: lib));
      await t.pumpAndSettle();
      await press(t, 'Devices');
      await press(t, 'Pair phone, tablet or Deck');
      expect(find.text('LAN off'), findsOneWidget);
      expect(find.text('Enable for 10 minutes'), findsNothing);
      expect(find.text('Living room Deck'), findsNothing);
      await press(t, 'Manage saved devices offline');
      await press(t, 'Living room Deck');
      expect(find.text('Share app status with this device'), findsOneWidget);
      await press(t, 'Share app status with this device');
      expect(find.text('Controller only • No incoming access'), findsOneWidget);
      await press(t, 'Save permissions');
      expect(find.text('LAN off'), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      await press(t, 'Pair phone, tablet or Deck');
      await press(t, 'Manage saved devices offline');
      await press(t, 'Living room Deck');
      expect(find.text('Controller only • No incoming access'), findsOneWidget);
      await press(t, 'Forget device');
      expect(find.text('Living room Deck'), findsNothing);
      expect(find.text('LAN off'), findsOneWidget);
      await press(t, 'Enable trusted devices');
      expect(find.text('Pair a device'), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      await press(t, 'Trusted devices');
      expect(find.text('Pair a device'), findsOneWidget);
      expect(find.text('Living room Deck'), findsNothing);
      await press(t, 'Stop');
      expect(find.text('LAN off'), findsOneWidget);
      expect(phone.downloadedApks, isEmpty);
      expect(
        lib.preferences.getKeys().any(
          (k) => k.startsWith('core.devices') || k.startsWith('core.lan'),
        ),
        isFalse,
      );
      await t.pumpWidget(const SizedBox.shrink());
    });
  }
  testWidgets(
    'A local preference cannot bypass a missing or mismatched vault grant',
    (t) async {
      final lib = (await t.runAsync(
        () => library(device: AndroidTestDevice(), offline: true),
      ))!;
      addTearDown(lib.dispose);
      await lib.preferences.setBool('devices.openVault.v2', true);
      FlutterSecureStorage.setMockInitialValues({
        'core.devices.foreground.v2': 'in:invalid',
      });
      await t.pumpWidget(CoreApp(library: lib));
      await t.pumpAndSettle();
      await press(t, 'Devices');
      await press(t, 'Trusted devices');
      expect(find.text('LAN off'), findsOneWidget);
      expect(find.textContaining('Secure storage unavailable'), findsOneWidget);
      expect(find.text('Use temporary pairing'), findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'Mac desktop enters Devices as a controller with no legacy receiver',
    (t) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      try {
        final lib = (await t.runAsync(() => library(offline: true)))!;
        addTearDown(lib.dispose);
        FlutterSecureStorage.setMockInitialValues({});
        await t.pumpWidget(CoreApp(library: lib));
        await t.pumpAndSettle();
        await press(t, 'Devices');
        expect(
          find.text('This device · macOS · Controller only'),
          findsOneWidget,
        );
        expect(find.text('Use temporary pairing'), findsNothing);
        expect(find.text('LAN off'), findsOneWidget);
        await press(t, 'Enable trusted devices');
        expect(find.text('Pair a device'), findsOneWidget);
        expect(find.text('Allow incoming sharing'), findsNothing);
        await press(t, 'Stop');
        await t.pumpWidget(const SizedBox.shrink());
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );
}
