import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../domain/game_feed.dart';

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
  GameFeed current;
  String? _etag;
  DateTime? _checked;
  Future<void>? _active;
  Completer<void>? _abort;
  bool _disposed = false;
  bool stale = false;

  GameCatalog(this.preferences, this.client, String seed)
    : current = GameFeed.parse(seed) {
    try {
      final cache = preferences.getString(_key);
      if (cache == null || cache.length > gameFeedLimit * 2 + 1024) return;
      final stored = jsonDecode(cache) as Map;
      final raw = stored['data'] as String;
      if (stored['checksum'] != sha256.convert(utf8.encode(raw)).toString()) {
        return;
      }
      current = GameFeed.parse(raw, previous: current);
      _etag = _safe(stored['etag']);
      final last = DateTime.tryParse(stored['checked'] as String);
      if (last != null && !last.isAfter(DateTime.now())) _checked = last;
    } catch (_) {
      /* Missing, corrupt or older than the bundled catalog. */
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
        _checked = DateTime.now();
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
      final stored = jsonEncode({
        'data': raw,
        'checksum': sha256.convert(utf8.encode(raw)).toString(),
        'etag': tag,
        'checked': now.toIso8601String(),
      });
      if (!await preferences.setString(_key, stored)) {
        throw StateError('Catalog cache unavailable');
      }
      if (_disposed) return;
      final changed = feed.revision != current.revision;
      current = feed;
      _etag = tag;
      _checked = now;
      stale = false;
      if (changed) notifyListeners();
    } catch (_) {
      stale = true;
      _checked = DateTime.now();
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
