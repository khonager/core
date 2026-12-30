import 'dart:convert';
import 'dart:io';

import 'package:core_app/data/game_catalog.dart';
import 'package:core_app/data/github.dart';
import 'package:core_app/data/library.dart';
import 'package:core_app/data/windows_games.dart';
import 'package:core_app/domain/project.dart';
import 'package:core_app/platform/catalog_link.dart' show Item;
import 'package:core_app/platform/device.dart';
import 'package:core_app/ui/desktop_filter.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/windows_update_fakes.dart' show TestWindowsDevice;

// Keep widget registrations out of this isolate. They replace HttpClient
// with a stub that cannot verify the public release on a Windows runner.
class _Client extends http.BaseClient {
  final client = http.Client();
  final String seed;
  final seen = <Uri>[];
  final route = Platform.environment['GRAM_VERIFY'];
  _Client(this.seed);
  @override
  Future<http.StreamedResponse> send(http.BaseRequest req) async {
    final uri = req.url;
    seen.add(uri);
    if (req.headers.containsKey('Authorization') ||
        req.followRedirects ||
        uri.scheme != 'https' ||
        uri.userInfo.isNotEmpty ||
        uri.port != 443) {
      throw StateError('Unexpected credentials, redirects or protocol');
    }
    if (uri == GameCatalog.endpoint.resolve('gram-v1.json')) {
      if (route == null) return client.send(req);
      return http.StreamedResponse(
        Stream.value(utf8.encode(seed)),
        200,
        headers: {'etag': '"gram"'},
      );
    }
    const file = 'Gram-0.1.2-Windows-x86_64.zip';
    if (uri.toString() ==
        'https://github.com/khonager/core/releases/download/gram-0.1.2/$file') {
      if (route != null) {
        final f = File('$route/$file');
        return http.StreamedResponse(
          f.openRead(),
          200,
          contentLength: f.lengthSync(),
        );
      }
    } else if (uri.host != 'release-assets.githubusercontent.com' &&
        uri.host != 'objects.githubusercontent.com') {
      throw StateError('Unexpected origin');
    }
    return client.send(req);
  }

  @override
  void close() => client.close();
}

void main() {
  final raw = File('assets/gram-v1.json').readAsStringSync();
  test(
    'Gram managed Development install, no login, restart, launcher and save',
    () async {
      expect(HttpOverrides.current, isNull);
      if (Platform.isWindows) {
        // Flutter tests default to Android even on Windows runners. Keep the
        // native architecture and actual Windows filesystem checks enabled.
        final prior = debugDefaultTargetPlatformOverride;
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        addTearDown(() => debugDefaultTargetPlatformOverride = prior);
        expect(Device().windowsX64, isTrue);
      }
      final tmp = await Directory.systemTemp.createTemp('gram-public-');
      addTearDown(() => tmp.delete(recursive: true));
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final client = _Client(raw);
      final feed = GameCatalog.gram(prefs, client, raw);
      final lib = Library(
        preferences: prefs,
        device: Platform.isWindows ? Device() : TestWindowsDevice(),
        github: GitHub(client: client),
        gramGames: feed,
      );
      addTearDown(lib.dispose);
      final data =
          (jsonDecode(File('assets/catalog.json').readAsStringSync()) as List);
      lib.projects = data
          .cast<Map<String, dynamic>>()
          .map(Project.fromJson)
          .map((p) => p.windowsReleaseProject)
          .toList();
      for (final p in lib.projects) {
        lib.states[p.id] = ProjectState();
      }
      final gram = lib.projects.singleWhere((p) => p.id == 'gram');
      expect(gram.name, 'Gram');
      expect(lib.prefersDevelopment(gram), true);
      expect(lib.github.connected, isFalse);
      final save = File('${tmp.path}/slot')..writeAsStringSync('keep');

      final games = WindowsGames(lib, profile: tmp);
      addTearDown(games.dispose);
      await feed.refresh();
      expect(feed.recentlyVerified, isTrue);
      expect(client.seen, [GameCatalog.endpoint.resolve('gram-v1.json')]);
      final row = feed.current.windows.single;
      expect(row.size, 42113017);
      expect(
        row.digest,
        'sha256:3c7d2c737e9b4f1ff7c9be63a14c35a4c13c67d4a44db2f65e14cc0ef8937e80',
      );
      expect(
        row.pack,
        'sha256:55f0e292ac87073d2086f0a3ea30e7065eff7b213ee3257dfaaae6d26cfc10db',
      );
      final filter = DesktopFilter(library: lib)..group = CatalogGroup.games;
      expect(filter.accepts(gram, lib.device), isTrue);
      expect(games.localOffer(gram, false), isNull);
      expect(games.localOffer(gram, true)?.version, '0.1.2');
      expect(await games.installed(Item.gram), isNull);
      await games.installLocal(gram);
      expect(await games.installed(Item.gram), '0.1.2', reason: games.status);
      await expectLater(games.installLocal(gram), throwsStateError);
      final restarted = WindowsGames(lib, profile: tmp);
      addTearDown(restarted.dispose);
      expect(await restarted.installed(Item.gram), '0.1.2');
      final exe = tmp
          .listSync(recursive: true)
          .whereType<File>()
          .singleWhere((f) => f.path.endsWith('Gram.exe'));
      // Directory listings use backslashes on Windows while Core may join
      // with forward slashes. Require the same file on disk in either case.
      final target = restarted.verifiedExecutable!;
      expect(await FileSystemEntity.identical(exe.path, target.path), isTrue);
      if (Platform.isWindows) {
        final log = File('${tmp.path}/startup.log');
        final result = await Process.run(
          target.path,
          [
            '--headless',
            '--xr-mode',
            'off',
            '--verbose',
            '--log-file',
            log.path,
            '--fixed-fps',
            '60',
            '--quit-after',
            '120',
          ],
          workingDirectory: exe.parent.path,
          environment: {'APPDATA': tmp.path, 'LOCALAPPDATA': tmp.path},
        );
        expect(result.exitCode, 0);
        expect(log.readAsStringSync(), contains('scripts/Main.gdc'));
        expect(log.readAsStringSync(), contains('Main.tscn'));
        expect(log.readAsStringSync(), isNot(contains('SCRIPT ERROR:')));
      }
      final pack = File('${exe.parent.path}/Gram.pck');
      pack.writeAsStringSync('damaged');
      await expectLater(restarted.installed(Item.gram), throwsA(anything));
      expect(save.readAsStringSync(), 'keep');
      expect(client.seen.where((u) => u.host == 'github.com'), hasLength(1));
      expect(client.seen.any((u) => u.host == 'api.github.com'), isFalse);
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
