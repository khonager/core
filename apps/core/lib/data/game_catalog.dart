import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../domain/game_feed.dart';
import '../domain/windows_app.dart';
import '../platform/catalog_cache.dart' show CatalogCache;

/// Same GitHub repository as the public binaries. Never send the GitHub
/// session here, follow redirects or accept a user-selected catalog origin.
class GameCatalog extends _PublicCatalog<GameFeed> {
  static final endpoint = Uri.parse(
    'https://raw.githubusercontent.com/khonager/core/refs/heads/catalog/development-v1/games.json',
  );
  _PublicCatalog<EosHistory>? _history;
  Map<String, GameRecord> get bridges => _history?.current.entries ?? const {};
  bool get bridgesUnavailable => _history?.stale ?? false;

  Future<void> loadBridges({bool force = false}) async {
    if (_disposed || _endpoint != endpoint) return;
    final history = _history ??= _PublicCatalog<EosHistory>(
      preferences,
      client,
      EosHistory.empty,
      endpoint.resolve('eos-history-v1.json'),
      'games.public.eos.history.v1',
      EosHistory.parse,
      (v) => v.revision,
      cache?.eosHistory,
    );
    await history.refresh(force: force);
  }

  @override
  void dispose() {
    _history?.dispose();
    super.dispose();
  }

  // Dedicated schema so older Core clients keep their working games feed.
  GameCatalog.gram(
    SharedPreferences prefs,
    http.Client httpClient,
    String data, {
    CatalogCache? cache,
  }) : super(
         prefs,
         httpClient,
         data,
         endpoint.resolve('gram-v1.json'),
         'games.gram.v1',
         (s, {previous}) => GameFeed.parse(s, previous: previous, gram: true),
         (v) => v.revision,
         cache,
       );

  GameCatalog.extra(
    SharedPreferences prefs,
    http.Client httpClient,
    String data, {
    CatalogCache? cache,
  }) : super(
         prefs,
         httpClient,
         data,
         endpoint.resolve('extra-v1.json'),
         'games.extra.v1',
         (s, {previous}) => GameFeed.parse(s, previous: previous, extra: true),
         (v) => v.revision,
         cache,
       );
  GameCatalog(
    SharedPreferences prefs,
    http.Client httpClient,
    String data, {
    CatalogCache? cache,
  }) : super(
         prefs,
         httpClient,
         data,
         endpoint,
         'games.public.linux.v1',
         GameFeed.parse,
         (v) => v.revision,
         cache,
       );
}

class WindowsCatalog extends _PublicCatalog<WindowsFeed> {
  static final endpoint = GameCatalog.endpoint.resolve('windows-v3.json');
  DateTime? get lastCheck => _lastSuccess;
  WindowsCatalog(
    SharedPreferences prefs,
    http.Client httpClient,
    String data, {
    CatalogCache? cache,
  }) : super(
         prefs,
         httpClient,
         data,
         endpoint,
         'windows.public.v2',
         WindowsFeed.parse,
         (v) => v.revision,
         cache,
       );
}

class _PublicCatalog<T extends Object> extends ChangeNotifier {
  final Uri _endpoint;
  final String _key;
  final T Function(String raw, {T? previous}) parse;
  final int Function(T) revision;
  static const _ttl = Duration(minutes: 5);
  final SharedPreferences preferences;
  final http.Client client;
  late T current;
  String? _etag;
  DateTime? _checked, _lastSuccess, _retryUntil;
  int _quietDelay = 0;

  // Apply failure backoff per feed. A throttled game catalog must not
  // prevent checks for installed apps in a healthy catalog.
  Future<void> refreshQuietly() {
    final last = _checked;
    if (stale && last != null && _quietDelay > 0) {
      final age = DateTime.now().difference(last);
      if (!age.isNegative && age < Duration(minutes: _quietDelay)) {
        return Future.value();
      }
    }
    return refresh();
  }

  bool get recentlyVerified {
    final last = _lastSuccess;
    if (last == null || stale) return false;
    final elapsed = DateTime.now().difference(last);
    return !elapsed.isNegative && elapsed < const Duration(minutes: 15);
  }

  Future<void>? _active;
  Completer<void>? _abort;
  bool _disposed = false;
  bool stale = false;

  final CatalogCache? cache;
  final T _seed;
  late String _raw;

  _PublicCatalog(
    this.preferences,
    this.client,
    String seed,
    this._endpoint,
    this._key,
    this.parse,
    this.revision,
    this.cache,
  ) : _seed = parse(seed) {
    current = _seed;
    _raw = seed;
    try {
      final stored = _decode(
        cache == null ? preferences.getString(_key) : cache!.read(),
      );
      if (stored == null) return;
      final raw = stored['data'] as String;
      current = parse(raw, previous: current);
      _raw = raw;
      _etag = _safe(stored['etag']);
      final last = DateTime.tryParse(stored['checked'] as String);
      if (last != null && !last.isAfter(DateTime.now())) {
        _lastSuccess = _checked = last;
      }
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
      T latest;
      try {
        latest = parse(data, previous: _seed);
      } catch (_) {
        return; // Corrupt or older than the bootstrap.
      }
      // A concurrent newer feed or a conflicting immutable entry vetoes the
      // write. Never discard that feed just because our request started first.
      parse(raw, previous: latest);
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
    if (_retryUntil?.isAfter(DateTime.now()) == true) {
      return Future.value();
    }
    final age = _checked == null ? null : DateTime.now().difference(_checked!);
    if (!force && age != null && !age.isNegative && age < _ttl) {
      return Future.value();
    }
    return _active = _load().whenComplete(() => _active = null);
  }

  Future<void> _load() async {
    final wasStale = stale;
    final abort = _abort = Completer<void>();
    final deadline = Timer(const Duration(seconds: 12), () {
      if (!abort.isCompleted) abort.complete();
    });
    try {
      final req = http.AbortableRequest(
        'GET',
        _endpoint,
        abortTrigger: abort.future,
      )..followRedirects = false;
      if (_etag != null) req.headers['If-None-Match'] = _etag!;
      final res = await client.send(req).timeout(const Duration(seconds: 12));
      if (res.statusCode == 403 ||
          res.statusCode == 429 ||
          res.statusCode == 503) {
        final seconds = int.tryParse(res.headers['retry-after'] ?? '');
        if (seconds != null && seconds > 0) {
          _retryUntil = DateTime.now().add(
            Duration(seconds: seconds.clamp(1, 86400)),
          );
        }
      }
      if (res.statusCode == 304 && _etag != null) {
        await res.stream.listen(null).cancel();
        final now = DateTime.now();
        await _save(_raw, _etag, now);
        _retryUntil = null;
        _lastSuccess = _checked = now;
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
      final feed = parse(raw, previous: current);
      if (_disposed || abort.isCompleted) return;
      final tag = _safe(res.headers['etag']);
      final now = DateTime.now();
      await _save(raw, tag, now);
      if (_disposed) return;
      final changed = revision(feed) != revision(current);
      current = feed;
      _raw = raw;
      _etag = tag;
      _retryUntil = null;
      _lastSuccess = _checked = now;
      stale = false;
      if (changed) notifyListeners();
    } catch (_) {
      _quietDelay = (_quietDelay * 2).clamp(30, 120);
      stale = true;
      _checked = DateTime.now();
      // A competing owner process may have committed a newer feed. Reuse
      // that snapshot only if it also advances our last accepted history.
      if (!_disposed && cache != null) {
        try {
          final saved = _decode(cache!.read());
          final raw = saved?['data'] as String?;
          if (raw == null) return;
          final latest = parse(raw, previous: current);
          if (revision(latest) <= revision(current)) return;
          current = latest;
          _raw = raw;
          _etag = _safe(saved?['etag']);
          notifyListeners();
        } catch (_) {
          // An unreadable or incompatible cache cannot displace current.
        }
      }
    } finally {
      if (!stale) _quietDelay = 0;
      deadline.cancel();
      _abort = null;
      if (!_disposed && this is WindowsCatalog && wasStale != stale) {
        notifyListeners();
      }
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
