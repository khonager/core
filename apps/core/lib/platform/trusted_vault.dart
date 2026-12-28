import 'dart:async';
import 'dart:convert';

import 'catalog_link.dart';

/// An owner-approved binding. The label is local only and is never an identity.
final class TrustedPeer {
  final String code, name, _revision;
  final Set<Permission> rights;
  final Set<Item> items;
  late final Pairing pairing;

  TrustedPeer._(
    TrustedVault vault,
    DeviceKeys keys,
    this.code,
    this.name,
    this._revision,
    Set<Permission> permissions,
    Set<Item> projects,
  ) : rights = Set.unmodifiable(permissions),
      items = Set.unmodifiable(projects) {
    require(codeOK(code) && code != keys.code && validCode(_revision));
    require(
      TrustedVault.validName(name) && (rights.isEmpty || items.isNotEmpty),
    );
    // Pairing only reads this grant. Mutations are local vault operations.
    // Its short audit ring never reaches secure storage or a network frame.
    final grant = jsonEncode([_revision, for (final p in rights) p.name]);
    String? audit;
    pairing = Pairing(
      keys,
      code,
      (key) async {
        if (key.endsWith('.audit')) return audit;
        return await vault.valid(this) ? grant : null;
      },
      (key, value) async {
        require(key.endsWith('.audit'));
        audit = value;
      },
    );
  }

  List<Object> _record() => [
    code,
    name,
    _revision,
    [for (final p in rights) p.name],
    [for (final item in items) item.name],
  ];
}

/// The callbacks must use the platform vault, never preferences or disk files.
/// Closing the screen disconnects transports. Only [forget] deletes trust.
final class TrustedVault {
  TrustedVault(this._read, this._save);
  final Read _read;
  final Save _save;
  // Serialize local mutations across overlapping Devices routes. A stale
  // cached copy must never be written over another route's newer grant.
  static Future<void>? _writes;

  static Future<T> _serialize<T>(Future<T> Function() operation) async {
    final previous = _writes;
    final done = Completer<void>();
    _writes = done.future;
    try {
      if (previous != null) await previous;
      return await operation();
    } finally {
      if (identical(_writes, done.future)) _writes = null;
      done.complete();
    }
  }

  static const _key = 'core.devices.trust.v1';
  static const maxPeers = 8;
  static final _label = RegExp(
    r"^[\p{L}\p{N}][\p{L}\p{N}\p{M} ._'’()-]*$",
    unicode: true,
  );
  static bool validName(String name) =>
      name.length <= 32 && name == name.trim() && _label.hasMatch(name);

  DeviceKeys? _keys;
  String? _snapshot;
  int _epoch = 0;
  bool _busy = false;
  Map<String, TrustedPeer> _records = {};
  List<TrustedPeer> get peers => List.unmodifiable(_records.values);

  String _encode(DeviceKeys keys, Map<String, TrustedPeer> records) {
    require(records.length <= maxPeers);
    final signers = {keys.code.substring(44)};
    final revisions = <String>{};
    for (final p in records.values) {
      require(signers.add(p.code.substring(44)) && revisions.add(p._revision));
    }
    return jsonEncode([
      1,
      keys.code,
      [for (final p in records.values) p._record()],
    ]);
  }

  Future<DeviceKeys> open() async {
    require(!_busy && _keys == null);
    _busy = true;
    final epoch = _epoch;
    try {
      final (keys, saved) = await _serialize(() async {
        final saved = await _read(_key);
        final keys = await DeviceKeys.load(_read, (slot, value) async {
          // Never regenerate an identity underneath existing trust.
          require(saved == null && epoch == _epoch);
          await _save(slot, value);
        });
        return (keys, saved);
      });
      require(epoch == _epoch);
      final records = <String, TrustedPeer>{};
      if (saved != null) {
        require(saved.length <= 8192);
        final doc = jsonDecode(saved) as List;
        require(doc.length == 3 && doc[0] == 1 && doc[1] == keys.code);
        final rows = doc[2] as List;
        require(rows.length <= maxPeers);
        for (final raw in rows) {
          final row = raw as List;
          require(row.length == 5 && !records.containsKey(row[0]));
          final p = TrustedPeer._(
            this,
            keys,
            row[0],
            row[1],
            row[2],
            (row[3] as List)
                .cast<String>()
                .map(Permission.values.byName)
                .toSet(),
            (row[4] as List).cast<String>().map(Item.values.byName).toSet(),
          );
          records[p.code] = p;
        }
        // Refuse duplicates, unknown schema or noncanonical encodings.
        require(_encode(keys, records) == saved);
      }
      _records = records;
      _keys = keys;
      _snapshot = saved;
      return keys;
    } catch (_) {
      close();
      throw StateError('Secure device identity or trust records unavailable');
    } finally {
      _busy = false;
    }
  }

  Future<bool> valid(TrustedPeer peer) async {
    bool current() => !_busy && identical(_records[peer.code], peer);
    if (!current()) return false;
    try {
      await _writes;
      final value = await _read(_key);
      if (!current()) return false;
      if (value == _snapshot) return true;
    } catch (_) {
      if (!current()) return false;
    }
    // No standing grants when the vault is inaccessible or changed elsewhere.
    close();
    return false;
  }

  /// Call only after local fingerprint confirmation or explicit permission edit.
  Future<TrustedPeer> remember(
    String code,
    String name,
    Set<Permission> rights,
    Set<Item> items,
  ) async {
    require(!_busy && _keys != null);
    final peer = TrustedPeer._(
      this,
      _keys!,
      code,
      name,
      nonce(),
      rights,
      items,
    );
    await _replace(code, peer);
    return peer;
  }

  Future<void> forget(String code) async {
    require(!_busy && _records.containsKey(code));
    await _replace(code, null);
  }

  Future<void> _replace(String code, TrustedPeer? next) async {
    final changed = Map.of(_records)..remove(code);
    if (next != null) changed[code] = next;
    final encoded = _encode(_keys!, changed);
    final epoch = _epoch;
    _busy = true;
    final before = _snapshot;
    _records[code]?.pairing.disconnect();
    try {
      await _serialize(() async {
        require(
          await _read(_key) == before && (next == null || epoch == _epoch),
        );
        // Persist an explicit empty list on final revocation. A null read
        // from a locked keyring cannot confirm a deletion.
        await _save(_key, encoded);
        require(await _read(_key) == encoded);
      });
      // A confirmed revocation survives leaving the route during its write.
      if (epoch != _epoch && next == null) return;
      require(epoch == _epoch);
      _records = changed;
      _snapshot = encoded;
    } catch (_) {
      close();
      throw StateError('Trust change unconfirmed. Reopen secure storage.');
    } finally {
      _busy = false;
    }
  }

  void close() {
    _epoch++;
    for (final p in _records.values) {
      p.pairing.disconnect();
    }
    _records = {};
    _keys = null;
    _snapshot = null;
  }
}
