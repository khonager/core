import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../domain/game_feed.dart';
import '../platform/catalog_cache.dart' show CatalogCache;

/// Same GitHub repository as the public binaries. Never send the GitHub
/// session here, follow redirects or accept a user-selected catalog origin.
class GameCatalog extends ChangeNotifier {
  static final endpoint = Uri.parse(
    'https://raw.githubusercontent.com/khonager/core/refs/heads/catalog/development-v1/games.json',
  );
  static const _key = 'games.public.linux.v1';
  static const _ttl = Duration(minutes: 5);
  final SharedPreferences preferences;
  final http.Client client;
  late GameFeed current;
  String? _etag;
  DateTime? _checked;
  Future<void>? _active;
  Completer<void>? _abort;
  bool _disposed = false;
  bool stale = false;

  final CatalogCache? cache;
  final GameFeed _seed;
  late String _raw;

  GameCatalog(this.preferences, this.client, String seed, {this.cache})
    : _seed = GameFeed.parse(seed) {
    current = _seed;
    _raw = seed;
    try {
      final stored = _decode(
        cache == null ? preferences.getString(_key) : cache!.read(),
      );
      if (stored == null) return;
      final raw = stored['data'] as String;
      current = GameFeed.parse(raw, previous: current);
      _raw = raw;
      _etag = _safe(stored['etag']);
      final last = DateTime.tryParse(stored['checked'] as String);
      if (last != null && !last.isAfter(DateTime.now())) _checked = last;
    } catch (_) {
      /* Missing, corrupt or older than the bundled catalog. */
    }
  }
  Map? _decode(String? value) {
    if (value == null || value.length > gameFeedLimit * 2 + 1024) return null;
    try {
      final stored = jsonDecode(value) as Map;
      final raw = stored['data'] as String;
      return stored['checksum'] == sha256.convert(utf8.encode(raw)).toString()
          ? stored
          : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _save(String raw, String? tag, DateTime now) async {
    final stored = jsonEncode({
      'data': raw,
      'checksum': sha256.convert(utf8.encode(raw)).toString(),
      'etag': tag,
      'checked': now.toUtc().toIso8601String(),
    });
    void validate(String? previous) {
      if (_disposed || _abort?.isCompleted == true) throw StateError('Aborted');
      final data = _decode(previous)?['data'] as String?;
      if (data == null) return;
      GameFeed latest;
      try {
        latest = GameFeed.parse(data, previous: _seed);
      } catch (_) {
        return; // Corrupt or older than the bootstrap.
      }
      // A concurrent newer feed or a conflicting immutable entry vetoes the
      // write. Never discard that feed just because our request started first.
      GameFeed.parse(raw, previous: latest);
    }

    if (cache case final disk?) return disk.replace(stored, validate);
    final previous = preferences.getString(_key);
    validate(previous);
    try {
      if (!await preferences.setString(_key, stored)) {
        throw StateError('Catalog cache unavailable');
      }
    } catch (_) {
      // Legacy SharedPreferences updates its in-memory view before commit.
      if (preferences.getString(_key) == stored) {
        if (previous == null) {
          await preferences.remove(_key);
        } else {
          await preferences.setString(_key, previous);
        }
      }
      rethrow;
    }
  }

  String? _safe(Object? tag) =>
      tag is String && RegExp(r'^(W/)?"[a-zA-Z0-9._-]{1,120}"$').hasMatch(tag)
      ? tag
      : null;

  Future<void> refresh({bool force = false}) {
    if (_disposed) return Future.value();
    if (_active != null) return _active!;
    final age = _checked == null ? null : DateTime.now().difference(_checked!);
    if (!force && age != null && !age.isNegative && age < _ttl) {
      return Future.value();
    }
    return _active = _load().whenComplete(() => _active = null);
  }

  Future<void> _load() async {
    final abort = _abort = Completer<void>();
    final deadline = Timer(const Duration(seconds: 12), () {
      if (!abort.isCompleted) abort.complete();
    });
    try {
      final req = http.AbortableRequest(
        'GET',
        endpoint,
        abortTrigger: abort.future,
      )..followRedirects = false;
      if (_etag != null) req.headers['If-None-Match'] = _etag!;
      final res = await client.send(req).timeout(const Duration(seconds: 12));
      if (res.statusCode == 304 && _etag != null) {
        await res.stream.listen(null).cancel();
        final now = DateTime.now();
        await _save(_raw, _etag, now);
        _checked = now;
        stale = false;
        return;
      }
      if (res.statusCode != 200 || (res.contentLength ?? 0) > gameFeedLimit) {
        await res.stream.listen(null).cancel();
        throw const FormatException();
      }
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in res.stream.timeout(
        const Duration(seconds: 12),
      )) {
        if (bytes.length + chunk.length > gameFeedLimit || abort.isCompleted) {
          throw const FormatException();
        }
        bytes.add(chunk);
      }
      final raw = utf8.decode(bytes.takeBytes());
      final feed = GameFeed.parse(raw, previous: current);
      if (_disposed || abort.isCompleted) return;
      final tag = _safe(res.headers['etag']);
      final now = DateTime.now();
      await _save(raw, tag, now);
      if (_disposed) return;
      final changed = feed.revision != current.revision;
      current = feed;
      _raw = raw;
      _etag = tag;
      _checked = now;
      stale = false;
      if (changed) notifyListeners();
    } catch (_) {
      stale = true;
      _checked = DateTime.now();
      // A competing owner process may have committed a newer feed. Reuse
      // that snapshot only if it also advances our last accepted history.
      if (!_disposed && cache != null) {
        try {
          final saved = _decode(cache!.read());
          final raw = saved?['data'] as String?;
          if (raw == null) return;
          final latest = GameFeed.parse(raw, previous: current);
          if (latest.revision <= current.revision) return;
          current = latest;
          _raw = raw;
          _etag = _safe(saved?['etag']);
          notifyListeners();
        } catch (_) {
          // An unreadable or incompatible cache cannot displace current.
        }
      }
    } finally {
      deadline.cancel();
      _abort = null;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    final abort = _abort;
    if (abort != null && !abort.isCompleted) abort.complete();
    super.dispose();
  }
}
