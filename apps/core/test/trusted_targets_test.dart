import 'dart:async';
import 'package:core_app/data/linux_game.dart';
import 'package:core_app/data/trusted_targets.dart';
import 'package:core_app/platform/catalog_link.dart';
import 'package:core_app/platform/linux_store.dart';
import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter_test/flutter_test.dart';
import 'widget_test.dart' show library, TestDevice, AndroidTestDevice;

class _Phone extends AndroidTestDevice {
  final queried = <String>[];
  bool compatible = true;
  String? installed = '0.1.3-dev.101';
  void Function()? onStatus;

  @override
  Future<List<String>> supportedAbis() async => [
    compatible ? 'arm64-v8a' : 'riscv64',
  ];

  @override
  Future<Map<String, dynamic>> status(String id, String? packageId) async {
    queried.add(id);
    onStatus?.call();
    return {
      'phase': 'none',
      if (id == 'tipstroke.dev' && installed != null) ...{
        'version': installed,
        'identity': 'never-share-this',
      },
    };
  }
}

class _Store extends LinuxStore {
  _Store() : super(dataHome: '/unused');
  @override
  Future<Map<String, dynamic>?> localEntry(String id) async {
    expect(id, 'elemental');
    return {'dev': true, 'version': '0.33.0', 'digest': 'private'};
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'Android inventory limits local status reads and blocks incompatible peers',
    () async {
      final phone = _Phone();
      var network = 0;
      final lib = await library(
        device: phone,
        releaseResponse: (uri) {
          network++;
          return null;
        },
      );
      addTearDown(lib.dispose);
      final targets = TrustedTargets(lib, const []);
      addTearDown(targets.dispose);
      phone.queried.clear();
      network = 0;
      expect(targets.system, System.android);
      expect(targets.available, isNot(contains(Item.elemental)));
      final rows = await targets.inventory({
        Item.elemental,
        Item.tipstroke,
      }, () => true);
      expect(rows, [
        (item: Item.tipstroke, version: '0.1.3-dev.101', development: true),
      ]);
      expect(phone.queried, ['tipstroke.dev']);
      expect(network, 0);
      phone.queried.clear();
      phone.compatible = false;
      expect(await targets.inventory({Item.tipstroke}, () => true), isEmpty);
      await expectLater(
        targets.resolve(Item.tipstroke, (_, _, _, _) async => true, () => true),
        throwsStateError,
      );
      expect(phone.queried, isEmpty);
      expect(network, 0);
      expect(phone.downloadedApks, isEmpty);
    },
  );

  test(
    'No stale response on revoke, malformed OS version or listener cancellation',
    () async {
      final phone = _Phone();
      final lib = await library(device: phone);
      addTearDown(lib.dispose);
      final targets = TrustedTargets(lib, const []);
      addTearDown(targets.dispose);
      final allowed = {Item.tipstroke};
      phone.onStatus = allowed.clear;
      await expectLater(
        targets.inventory(allowed, () => true),
        throwsStateError,
      );
      phone.onStatus = targets.cancel;
      await expectLater(
        targets.inventory({Item.tipstroke}, () => true),
        throwsStateError,
      );
      phone.onStatus = null;
      phone.installed = 'do-not-send';
      await expectLater(
        targets.inventory({Item.tipstroke}, () => true),
        throwsStateError,
      );
      phone.installed = null;
      final rows = await targets.inventory({Item.tipstroke}, () => true);
      expect(rows.single.version, isNull);
      targets.dispose();
      await expectLater(
        targets.inventory({Item.tipstroke}, () => true),
        throwsStateError,
      );
    },
  );

  test(
    'Cancellation while approving invalidates the stale target and its callbacks',
    () async {
      final phone = _Phone();
      final lib = await library(device: phone);
      addTearDown(lib.dispose);
      final targets = TrustedTargets(lib, const []);
      addTearDown(targets.dispose);
      final answer = Completer<bool>();
      final target = await targets.resolve(
        Item.tipstroke,
        (peer, action, item, version) => answer.future,
        () => true,
      );
      expect(target.supported.keys, [Item.tipstroke]);
      await expectLater(target.inspect(Item.elemental), throwsStateError);
      final snapshot = await target.inspect(Item.tipstroke);
      final approved = target.approve(
        'peer',
        Permission.launch,
        Item.tipstroke,
        snapshot.installed,
      );
      targets.cancel();
      answer.complete(true);
      expect(await approved, false);
      await expectLater(target.inspect(Item.tipstroke), throwsStateError);
      await expectLater(
        target.execute(
          Permission.launch,
          Item.tipstroke,
          snapshot,
          () async => true,
        ),
        throwsStateError,
      );
      expect(phone.downloadedApks, isEmpty);
      expect(phone.launchedPackages, isEmpty);
    },
  );

  test(
    'Windows targets use the existing x64 allowlist and macOS has no installer',
    () async {
      final device = TestDevice()..overrideHost = TargetPlatform.windows;
      final lib = await library(device: device);
      addTearDown(lib.dispose);
      final windows = TrustedTargets(lib, const []);
      addTearDown(windows.dispose);
      expect(windows.system, System.windows);
      expect(windows.available, unorderedEquals([Item.odd, Item.shadow]));
      device.x64 = false;
      expect(windows.available, isEmpty);
      await expectLater(
        windows.resolve(Item.shadow, (_, _, _, _) async => true, () => true),
        throwsStateError,
      );
      device.overrideHost = TargetPlatform.macOS;
      final mac = TrustedTargets(lib, const []);
      addTearDown(mac.dispose);
      expect(mac.available, isEmpty);
      expect(await mac.inventory({Item.shadow}, () => true), isEmpty);
      await expectLater(
        mac.resolve(Item.shadow, (_, _, _, _) async => true, () => true),
        throwsStateError,
      );
    },
  );

  test(
    'Linux inventory reports receipt channel even after a local channel switch',
    () async {
      if (!LinuxStore.supported) return;
      final device = TestDevice()..overrideHost = TargetPlatform.linux;
      final lib = await library(device: device);
      addTearDown(lib.dispose);
      final game = LinuxGame(
        lib,
        lib.projects.singleWhere((p) => p.id == 'elemental'),
        store: _Store(),
      )..dev = false;
      addTearDown(game.dispose);
      final targets = TrustedTargets(lib, [game]);
      addTearDown(targets.dispose);
      expect(targets.system, System.linux);
      final rows = await targets.inventory({
        Item.elemental,
        Item.shadow,
      }, () => true);
      expect(rows, [
        (item: Item.elemental, version: '0.33.0', development: true),
      ]);
    },
  );
}
