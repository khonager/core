import 'dart:async';
import 'dart:io' show InternetAddress;
import 'package:core_app/main.dart';
import 'package:core_app/platform/catalog_link.dart';
import 'package:core_app/ui/catalog_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'widget_test.dart' show AndroidTestDevice, library;

// Produce an authenticated receipt without listing interfaces or binding a LAN socket.
Future<Pairing> _pending() async {
  final own = await DeviceKeys.ephemeral(),
      other = await DeviceKeys.ephemeral();
  Future<Pairing> pair(
    DeviceKeys keys,
    String code,
    Set<Permission> rights,
  ) async {
    final db = <String, String?>{};
    final p = Pairing(keys, code, (k) async => db[k], (k, v) async {
      db[k] = v;
    });
    await p.enable(rights, (a, b, c) async => true);
    return p;
  }

  final sender = await pair(own, other.code, {});
  final receiver = await pair(other, own.code, {
    Permission.status,
    Permission.update,
  });
  final ip = InternetAddress.loopbackIPv4;
  final ready = Completer<int>();
  final target = Target(
    System.windows,
    {
      Item.shadow: {Permission.status, Permission.update},
    },
    (i) async => Snapshot('local', installed: '0.5.1', upgrade: '0.5.2'),
    (a, i, s, valid) async => Receipt.queued,
    (id, p, i, v) async => p == Permission.update && v == '0.5.2',
  );
  final waiting = Link(
    receiver,
    loopback: true,
  ).receive(ip, target, ready.complete);
  final reply = await Link(sender, loopback: true).request(
    ip,
    await ready.future,
    (s, d, menu) async =>
        menu.singleWhere((o) => o.action == Permission.update),
  );
  await waiting;
  expect(reply, Receipt.queued);
  await receiver.disable();
  return sender;
}

void main() {
  testWidgets(
    'Phone displays a session receipt, preserves it on failed check, and dismisses locally',
    (t) async {
      t.view.physicalSize = const Size(360, 720);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final dev = AndroidTestDevice();
      final lib = (await t.runAsync(() => library(device: dev)))!;
      addTearDown(lib.dispose);
      await t.pumpWidget(CoreApp(library: lib));
      await t.pumpAndSettle();
      await t.tap(find.text('Devices'));
      await t.pumpAndSettle();
      await t.tap(find.text('Pair phone, tablet or Deck'));
      await t.pumpAndSettle();
      expect(find.text('LAN off'), findsOneWidget);
      await t.ensureVisible(find.text('Use temporary pairing'));
      await t.tap(find.text('Use temporary pairing'));
      await t.pumpAndSettle();
      // Seed only the test's in-memory session. No shipping pairing shortcut.
      final pending = (await t.runAsync(_pending))!;
      final dynamic view = t.state(find.byType(CatalogSession));
      view.run((int generation) async {
        view.keys = pending.keys;
        view.peer = pending;
        return 'Queued';
      });
      await t.pumpAndSettle();
      expect(
        find.textContaining('0.5.2 · Windows · Development'),
        findsOneWidget,
      );
      final list = find
          .descendant(
            of: find.byType(CatalogSession),
            matching: find.byType(ListView),
          )
          .first;
      Future<void> press(String label) async {
        final key = find.text(label);
        if (key.evaluate().isEmpty) {
          await t.drag(list, const Offset(0, -480));
          await t.pumpAndSettle();
        }
        await t.ensureVisible(key);
        await t.pumpAndSettle();
        await t.tap(key);
        await t.pumpAndSettle();
        if (label != 'Stop & forget') {
          await t.drag(list, const Offset(0, 550));
          await t.pumpAndSettle();
        }
      }

      expect(find.text('View available actions'), findsNothing);
      await press('Check requested version'); // Address intentionally empty.
      expect(pending.pending, isNotNull);
      expect(find.textContaining('Outcome unknown'), findsOneWidget);
      await press('Dismiss tracking');
      expect(pending.pending, isNull);
      expect(find.textContaining('No cancellation sent'), findsOneWidget);
      expect(find.text('View available actions'), findsOneWidget);
      await press('Stop & forget');
      expect(find.text('LAN off'), findsOneWidget);
      expect(dev.downloadedApks, isEmpty);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );
}
