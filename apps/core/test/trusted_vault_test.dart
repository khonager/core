import 'dart:convert';
import 'package:core_app/platform/catalog_link.dart';
import 'package:core_app/platform/trusted_vault.dart';
import 'package:flutter_test/flutter_test.dart';

const _trust = 'core.devices.trust.v1';

/// Models platform secure reads and write failures entirely in memory.
class _Store {
  final values = <String, String>{};
  bool locked = false, drop = false;
  TrustedVault vault() => TrustedVault(
    (key) async {
      if (locked) throw StateError('Locked');
      return values[key];
    },
    (key, value) async {
      if (drop) return;
      if (value == null) {
        values.remove(key);
      } else {
        values[key] = value;
      }
    },
  );
}

void main() {
  late _Store store;
  late TrustedVault vault;
  late String remote, other, own;

  setUpAll(() async {
    remote = (await _Store().vault().open()).code;
    other = (await _Store().vault().open()).code;
  });
  setUp(() async {
    store = _Store();
    vault = store.vault();
    own = (await vault.open()).code;
  });
  tearDown(() => vault.close());

  test(
    'restart keeps distinct reviewed grants, never transient history',
    () async {
      final rights = {Permission.status, Permission.update};
      final items = {Item.elemental};
      final peer = await vault.remember(remote, 'Player’s Deck', rights, items);
      final controller = await vault.remember(other, 'Phone', {}, {});
      rights.add(Permission.install);
      items.add(Item.shadow);
      expect(peer.items, {Item.elemental});
      expect(() => peer.rights.add(Permission.install), throwsUnsupportedError);
      expect(await controller.pairing.permissions(), isEmpty);
      final before = Map.of(store.values);
      await peer.pairing.audit('local event');
      expect(store.values, before);
      vault.close();
      await expectLater(peer.pairing.permissions(), throwsStateError);

      vault = store.vault();
      expect((await vault.open()).code, own);
      expect(vault.peers.length, 2);
      final restored = vault.peers.singleWhere((p) => p.code == remote);
      expect(restored.name, 'Player’s Deck');
      expect(await restored.pairing.history(), isEmpty);
      expect(await restored.pairing.permissions(), {
        Permission.status,
        Permission.update,
      });
      expect(restored.items, {Item.elemental});
      expect(await vault.valid(peer), isFalse);
    },
  );

  test(
    'edits supersede a grant and forgotten peers cannot reconnect',
    () async {
      final old = await vault.remember(
        remote,
        'Deck',
        {Permission.update},
        {Item.elemental},
      );
      final revised = await vault.remember(
        remote,
        'Deck',
        {Permission.status},
        {Item.shadow},
      );
      expect(vault.peers, [revised]);
      expect(await vault.valid(old), isFalse);
      await expectLater(old.pairing.permissions(), throwsStateError);
      expect(await revised.pairing.permissions(), {Permission.status});
      final forget = vault.forget(remote);
      vault.close();
      await forget;
      await vault.open();
      expect(vault.peers, isEmpty);
      await expectLater(revised.pairing.permissions(), throwsStateError);
    },
  );

  test(
    'a stale route cannot write back a concurrently revoked grant',
    () async {
      await vault.remember(remote, 'Phone', {}, {});
      final stale = store.vault();
      await stale.open();
      final previous = stale.peers.single;
      await Future.wait([
        vault.forget(remote),
        expectLater(stale.remember(other, 'Second', {}, {}), throwsStateError),
      ]);
      expect(await stale.valid(previous), isFalse);
      await stale.open();
      expect(stale.peers, isEmpty);
      stale.close();
    },
  );

  test(
    'storage changes and failed revocation readback disable current links',
    () async {
      final peer = await vault.remember(remote, 'Tablet', {}, {});
      store.drop = true;
      await expectLater(vault.forget(remote), throwsStateError);
      expect(await vault.valid(peer), isFalse);
      expect(vault.peers, isEmpty);
      store.drop = false;
      await vault.open();
      final restored = vault.peers.single;
      store.locked = true;
      expect(await vault.valid(restored), isFalse);
      store.locked = false;
      expect(await vault.valid(restored), isFalse);
    },
  );

  test(
    'missing owner key cannot silently regenerate under existing trust',
    () async {
      await vault.remember(remote, 'Phone', {}, {});
      vault.close();
      store.values.removeWhere((key, _) => key != _trust);
      await expectLater(vault.open(), throwsStateError);
      expect(store.values.keys, [_trust]);
    },
  );

  test(
    'reject duplicate, unknown, mismatched and malformed secure records',
    () async {
      await vault.remember(
        remote,
        'Phone',
        {Permission.status},
        {Item.tipstroke},
      );
      vault.close();
      final row = jsonDecode(store.values[_trust]!)[2][0] as List;
      for (final malformed in [
        [
          1,
          other,
          [row],
        ],
        [
          2,
          own,
          [row],
        ],
        [
          1,
          own,
          [row, row],
        ],
        [
          1,
          own,
          [
            [
              ...row.take(3),
              ['admin'],
              ['tipstroke'],
            ],
          ],
        ],
        [
          1,
          own,
          [
            [
              ...row.take(4),
              ['unlisted-app'],
            ],
          ],
        ],
      ]) {
        store.values[_trust] = jsonEncode(malformed);
        await expectLater(vault.open(), throwsStateError);
        expect(vault.peers, isEmpty);
      }
    },
  );

  test('reject temporary, self, invalid labels and unscoped grants', () async {
    final temporary = await DeviceKeys.ephemeral();
    for (final invalid in [temporary.code, own, 'bad']) {
      await expectLater(
        vault.remember(invalid, 'Deck', {}, {}),
        throwsStateError,
      );
    }
    for (final label in ['', ' a', 'A\nB', 'A\u202eB', 'x' * 33]) {
      await expectLater(
        vault.remember(remote, label, {}, {}),
        throwsStateError,
      );
    }
    await expectLater(
      vault.remember(remote, 'Desk', {Permission.install}, {}),
      throwsStateError,
    );
    expect(store.values.containsKey(_trust), isFalse);
  });

  test('forget is selective and re-pair cannot revive an old handle', () async {
    final phone = await vault.remember(
      remote,
      'Phone',
      {Permission.status},
      {Item.tipstroke},
    );
    final laptop = await vault.remember(other, 'Laptop', {}, {});
    await vault.forget(remote);
    expect(await vault.valid(laptop), isTrue);
    expect(await vault.valid(phone), isFalse);
    final replacement = await vault.remember(remote, 'Phone', {}, {});
    expect(await replacement.pairing.permissions(), isEmpty);
    await expectLater(phone.pairing.permissions(), throwsStateError);
    final current = store.values[_trust]!;
    store.values[_trust] = 'malformed';
    expect(await vault.valid(laptop), isFalse);
    store.values[_trust] = current;
    expect(await vault.valid(replacement), isFalse);
  });

  test(
    'device limit rejects new grants without evicting an existing peer',
    () async {
      final existing = await vault.remember(remote, 'Phone', {}, {});
      for (var i = 1; i < TrustedVault.maxPeers; i++) {
        final code = (await _Store().vault().open()).code;
        await vault.remember(code, 'Device $i', {}, {});
      }
      final before = store.values[_trust];
      await expectLater(
        vault.remember(other, 'Too many', {}, {}),
        throwsStateError,
      );
      expect(store.values[_trust], before);
      expect(await vault.valid(existing), isTrue);
      expect(vault.peers.length, TrustedVault.maxPeers);
    },
  );
}
