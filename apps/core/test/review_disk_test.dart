import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:core_app/data/game_catalog.dart';
import 'package:core_app/platform/catalog_cache_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
// ignore: depend_on_referenced_packages
import 'package:path_provider_linux/path_provider_linux.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_linux/shared_preferences_linux.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

import 'review_feed_test.dart' show next, baseline, seed;

class TestPath extends PathProviderLinux {
  TestPath(this.root);
  final String root;
  @override
  Future<String> getApplicationSupportPath() async => root;
}

void main() {
  if (!Platform.isLinux) return;
  late Directory profile;
  setUp(() async {
    final initial = SharedPreferencesStorePlatform.instance;
    profile = await Directory.systemTemp.createTemp('core-catalog-review-');
    addTearDown(() async {
      SharedPreferences.resetStatic();
      SharedPreferencesStorePlatform.instance = initial;
      await profile.delete(recursive: true);
    });
  });

  Future<GameCatalog> start(MockClient client) async {
    SharedPreferences.resetStatic();
    SharedPreferencesStorePlatform.instance = SharedPreferencesLinux()
      ..pathProvider = TestPath(profile.path);
    final cat = GameCatalog(
      await SharedPreferences.getInstance(),
      client,
      seed,
      cache: LinuxCatalogCache(profile),
    );
    addTearDown(cat.dispose);
    return cat;
  }

  test(
    'Linux disk retains newest revision after two independent loaders finish out of order',
    () async {
      final begun = Completer<void>();
      final release = Completer<void>();
      final earlier = await start(
        MockClient((req) async {
          begun.complete();
          await release.future;
          return http.Response(jsonEncode(next(1)), 200);
        }),
      );
      final earlierStore = SharedPreferencesStorePlatform.instance;
      final later = await start(
        MockClient((req) async => http.Response(jsonEncode(next(2)), 200)),
      );
      final older = earlier.refresh();
      await begun.future.timeout(const Duration(seconds: 3));
      await later.refresh();
      final offline = MockClient(
        (req) async => throw const SocketException('offline'),
      );
      expect((await start(offline)).current.revision, baseline.revision + 2);
      SharedPreferencesStorePlatform.instance = earlierStore;
      release.complete();
      await older;
      expect(earlier.current.revision, baseline.revision + 2);
      final restarted = await start(offline);
      expect(restarted.current.revision, baseline.revision + 2);
    },
  );

  test(
    'unrelated setting write in an older Linux instance cannot erase accepted catalog',
    () async {
      final offline = MockClient(
        (req) async => throw const SocketException('offline'),
      );
      final earlier = await start(offline);
      final earlierStore = SharedPreferencesStorePlatform.instance;
      final later = await start(
        MockClient((req) async => http.Response(jsonEncode(next(2)), 200)),
      );
      await later.refresh();
      expect((await start(offline)).current.revision, baseline.revision + 2);
      SharedPreferencesStorePlatform.instance = earlierStore;
      expect(
        await earlier.preferences.setBool('review.sandbox.uiPreference', true),
        true,
      );
      final restarted = await start(offline);
      expect(restarted.current.revision, baseline.revision + 2);
    },
  );
  test('a failed commit leaves the last valid file intact', () async {
    final cat = await start(
      MockClient((req) async => http.Response(jsonEncode(next(1)), 200)),
    );
    await cat.refresh();
    expect(cat.current.revision, baseline.revision + 1);
    final disk = LinuxCatalogCache(profile);
    final before = disk.read();
    await expectLater(
      disk.replace('never published', (_) => throw const FormatException()),
      throwsFormatException,
    );
    expect(disk.read(), before);
    final lock = File('${disk.root.path}/public-games-v1.lock');
    await lock.delete();
    final target = File('${profile.path}/unrelated');
    await target.writeAsString('unchanged');
    await Link(lock.path).create(target.path);
    final again = await start(
      MockClient((req) async => http.Response(jsonEncode(next(2)), 200)),
    );
    await again.refresh(force: true);
    expect(again.stale, true);
    expect(disk.read(), before);
    expect(await target.readAsString(), 'unchanged');
  });
  test('304 for an older snapshot cannot roll back a newer writer', () async {
    final first = await start(
      MockClient(
        (req) async =>
            http.Response(jsonEncode(next(1)), 200, headers: {'etag': '"one"'}),
      ),
    );
    await first.refresh();
    final stale = await start(
      MockClient((req) async => http.Response('', 304)),
    );
    final latest = await start(
      MockClient(
        (req) async =>
            http.Response(jsonEncode(next(2)), 200, headers: {'etag': '"two"'}),
      ),
    );
    await latest.refresh(force: true);
    await stale.refresh(force: true);
    expect(stale.current.revision, baseline.revision + 2);
    final offline = await start(
      MockClient((req) async => throw const SocketException('offline')),
    );
    expect(offline.current.revision, baseline.revision + 2);
  });
}
