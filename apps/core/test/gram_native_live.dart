import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:core_app/data/core_updater.dart';
import 'package:core_app/data/deck_update_badge.dart';
import 'package:core_app/data/deck_updates.dart';
import 'package:core_app/data/game_catalog.dart';
import 'package:core_app/data/github.dart';
import 'package:core_app/data/library.dart';
import 'package:core_app/data/linux_game.dart';
import 'package:core_app/data/update_queue.dart';
import 'package:core_app/domain/game_feed.dart';
import 'package:core_app/domain/project.dart';
import 'package:core_app/main.dart';
import 'package:core_app/platform/device.dart';
import 'package:core_app/platform/linux_store.dart';
import 'package:core_app/platform/steam_art.dart';
import 'package:core_app/platform/steam_library.dart';
import 'package:core_app/platform/steam_shortcuts.dart';
import 'package:core_app/ui/desktop_filter.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _PC extends Device {
  @override
  bool get linux => true;
  @override
  bool get android => false;
  @override
  bool get windows => false;
  @override
  bool get windowsX64 => false;
}

class _Client extends http.BaseClient {
  final http.Client client;
  final String seed;
  final seen = <Uri>[];
  final bool liveCatalog;
  _Client(this.seed, {this.liveCatalog = false, http.Client? transport})
    : client = transport ?? http.Client();
  @override
  Future<http.StreamedResponse> send(http.BaseRequest req) async {
    final uri = req.url;
    seen.add(uri);
    if (req.headers.containsKey('Authorization') ||
        req.followRedirects ||
        uri.scheme != 'https' ||
        uri.userInfo.isNotEmpty ||
        uri.port != 443) {
      throw StateError('Credentials or redirects enabled');
    }
    if (uri == GameCatalog.endpoint.resolve('gram-v1.json')) {
      if (liveCatalog) return client.send(req);
      return http.StreamedResponse(
        Stream.value(utf8.encode(seed)),
        200,
        headers: {'etag': '"gram"'},
      );
    }
    const file = 'Gram-0.1.2-Linux-x86_64.tar.gz';
    if (uri.toString() ==
        'https://github.com/khonager/core/releases/download/gram-0.1.2/$file') {
      final route = Platform.environment['GRAM_VERIFY'];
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
  // The Steam artwork check needs Flutter assets. Keep the anonymous
  // integration client's real transport separate from the widget mock.
  final transport = http.Client();
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'Deck Games shows exactly one original Gram and its Development install action',
    (tester) async {
      expect(
        Platform.environment['XDG_DATA_HOME'],
        endsWith('/core-gamepad-data'),
      );
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final client = _Client(raw);
      final feed = GameCatalog.gram(prefs, client, raw);
      final lib = Library(
        preferences: prefs,
        device: _PC(),
        github: GitHub(client: client),
        gramGames: feed,
      );
      addTearDown(lib.dispose);
      final payload = await rootBundle.loadString('assets/catalog.json');
      lib.projects = (jsonDecode(payload) as List)
          .cast<Map<String, dynamic>>()
          .map(Project.fromJson)
          .where((p) => p.id == 'gram' || p.id == 'gram-witness')
          .map((p) => p.linuxLibraryProject)
          .toList();
      for (final p in lib.projects) {
        lib.states[p.id] = ProjectState();
      }
      await tester.pumpWidget(CoreApp(library: lib));
      for (var i = 0; i < 70; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
        await tester.pump(const Duration(milliseconds: 60));
        if (find.text('Gram').evaluate().isNotEmpty) break;
      }
      await tester.pumpAndSettle();
      await tester.tap(find.text('Games'));
      await tester.pumpAndSettle();
      expect(find.text('Gram'), findsWidgets);
      expect(find.text('Gram Witness'), findsNothing);
      await tester.tap(find.text('Gram').first);
      await tester.pumpAndSettle();
      expect(find.text('Install'), findsOneWidget);
      expect(find.text('Connect GitHub'), findsNothing);
      expect(client.seen.any((u) => u.host == 'api.github.com'), false);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );
  test('Gram feed is isolated, immutable and binds both native builds', () {
    final seed = GameFeed.parse(raw, gram: true);
    expect(seed.entries.keys, ['gram']);
    expect(seed.windows.single.game, 'gram');
    expect(() => GameFeed.parse(raw), throwsA(anything));
    expect(() => GameFeed.parse(raw, extra: true), throwsA(anything));
    for (final change in <void Function(Map)>[
      (m) => m['games'][0]['id'] = 'gram-witness',
      (m) => m['channel'] = 'stable',
      (m) => m['windows'][0]['name'] = '../Gram.exe',
      (m) => m['windows'][0]['id'] = m['games'][0]['assets'][0]['id'],
      (m) => m['games'][0]['assets'][0]['url'] = 'https://example.org',
      (m) => m['games'][0]['assets'][0]['size'] = 0,
      (m) => m['games'][0]['assets'][0]['digest'] = 'sha256:${'0' * 64}',
      (m) => m['games'][0]['tag'] = 'native-v0.1.1',
      (m) => m['windows'][0]['version'] = '0.1.1',
      (m) => m['windows'][0]['pack'] = 'sha256:${'a' * 64}',
      (m) => m.remove('windows'),
      (m) => m['revision'] = 0,
    ]) {
      final m = jsonDecode(raw) as Map;
      change(m);
      expect(
        () => GameFeed.parse(jsonEncode(m), previous: seed, gram: true),
        throwsA(anything),
      );
    }
  });
  test(
    'Gram managed Development install, no login, restart, launcher and save',
    () async {
      final tmp = await Directory.systemTemp.createTemp('gram-public-');
      addTearDown(() => tmp.delete(recursive: true));
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final client = _Client(
        raw,
        transport: transport,
        liveCatalog:
            Platform.environment['GRAM_VERIFY'] == null &&
            Platform.environment['GRAM_SEED_ONLY'] != '1',
      );
      final feed = GameCatalog.gram(prefs, client, raw);
      final lib = Library(
        preferences: prefs,
        device: _PC(),
        github: GitHub(client: client),
        gramGames: feed,
      );
      addTearDown(lib.dispose);
      final data =
          (jsonDecode(File('assets/catalog.json').readAsStringSync()) as List);
      lib.projects = data
          .cast<Map<String, dynamic>>()
          .map(Project.fromJson)
          .map((p) => p.linuxLibraryProject)
          .toList();
      for (final p in lib.projects) {
        lib.states[p.id] = ProjectState();
      }
      final gram = lib.projects.singleWhere((p) => p.id == 'gram');
      expect(gram.name, 'Gram');
      expect(lib.prefersDevelopment(gram), true);
      expect(lib.github.connected, isFalse);
      final save = File(
        '${tmp.path}/godot/app_userdata/Gram/endless_records.cfg',
      );
      await save.parent.create(recursive: true);
      const saved = '[records]\nscore=782\n';
      await save.writeAsString(saved, flush: true);

      final store = LinuxStore(dataHome: tmp.path);
      final game = LinuxGame(
        lib,
        gram,
        store: store,
        cache: Directory('${tmp.path}/cache'),
      );
      addTearDown(game.dispose);
      final base = Platform.environment['GRAM_PREVIOUS'];
      if (base != null) {
        final file = File(base);
        await store.install(
          id: 'gram',
          name: gram.name,
          executable: game.executable,
          requiredFiles: ['Gram-Linux/Gram.pck'],
          archive: file,
          digest: 'sha256:${await sha256.bind(file.openRead()).single}',
          size: await file.length(),
          version: '0.1.1',
          dev: true,
          sha: 'c' * 40,
          cancelled: () => false,
        );
      }
      await game.refresh();
      expect(game.needsAccess, false);
      expect(game.isPrivate, false);
      expect(game.cachedCatalog, false);
      expect(client.seen.single, GameCatalog.endpoint.resolve('gram-v1.json'));
      final core = CoreUpdater(cache: game.cache);
      addTearDown(core.dispose);
      final source = DeckUpdates([game], core);
      final queue = UpdateQueue(
        source,
        (_, _, _) => throw StateError('No additional review expected'),
      );
      addTearDown(queue.dispose);
      final badge = DeckUpdateBadge(source, queue)..visible = true;
      addTearDown(badge.dispose);
      expect(badge.value, base != null);
      expect(game.hasLocalRoute, true);
      final filter = DesktopFilter(
        library: lib,
        linuxAvailable: (p) => p.id == gram.id && game.hasLocalRoute,
      )..group = CatalogGroup.games;
      expect(filter.accepts(gram, lib.device, deck: true), true);
      if (base != null) expect(game.installed?['version'], '0.1.1');
      final prev = await store.verifiedShortcut(gram.id, game.executable);
      await game.select(false);
      expect(game.canInstall, false);
      expect(badge.value, false);
      await queue.scan(refresh: false);
      expect(queue.rows, isEmpty);
      await game.select(true);
      expect(game.canInstall, true);
      final version = game.offer!.version;
      expect(version, '0.1.2');
      final dir = await Directory(
        '${tmp.path}/.local/share/Steam/userdata/123/config',
      ).create(recursive: true);
      final sync = SteamLibrary(
        home: tmp.path,
        store: store,
        busy: () => false,
      );
      final shortcut = File('${dir.path}/shortcuts.vdf');
      late final int id;
      late final File custom;
      final grid = await Directory('${dir.path}/grid').create();
      void existingShortcut(String target) {
        final initial = SteamShortcuts.append(SteamShortcuts.empty, [
          (name: gram.name, launcher: target),
        ]).data;
        shortcut.writeAsBytesSync(initial);
        id = ByteData.sublistView(initial).getUint32(
          latin1.decode(initial).indexOf('appid\x00') + 6,
          Endian.little,
        );
        custom = File('${grid.path}/${id}_hero.jpg')
          ..writeAsStringSync('custom');
      }

      if (prev != null) existingShortcut(prev);
      expect(badge.value, base != null);
      await queue.scan(refresh: false);
      if (base == null) {
        expect(queue.rows, isEmpty);
        await game.install();
      } else {
        final item = queue.rows.single.item;
        expect(item.id, 'gram');
        expect(item.installed, '0.1.1');
        expect(item.version, version);
        expect(item.development, true);
        await queue.start();
        expect(
          queue.rows.single.stage,
          UpdateStage.done,
          reason: queue.rows.single.message,
        );
      }
      expect(badge.value, false);
      expect(game.problem, isNull);
      expect(game.installed?['version'], version);
      expect(game.installed?['digest'], game.offer!.digest);
      expect(game.canInstall, false);
      final launcher = (await store.verifiedShortcut(
        gram.id,
        game.executable,
      ))!;
      if (prev != null) expect(launcher, prev);
      if (prev == null) existingShortcut(launcher);
      final desktop = File(
        '${tmp.path}/applications/khonager-core-gram.desktop',
      );
      expect(desktop.readAsStringSync(), contains('Exec="$launcher"'));
      await sync.sync('123', [gram]);
      for (final slot in SteamArt.sizes.entries) {
        if (slot.key == '_hero') continue;
        final image = File('${grid.path}/$id${slot.key}.png').readAsBytesSync();
        final png = ByteData.sublistView(image);
        expect((png.getUint32(16), png.getUint32(20)), slot.value);
      }
      expect(custom.readAsStringSync(), 'custom');
      expect(File('${grid.path}/${id}_hero.png').existsSync(), false);
      final checked = shortcut.readAsBytesSync();
      await sync.sync('123', [gram]);
      expect(shortcut.readAsBytesSync(), checked);
      expect(latin1.decode(checked), contains(launcher));
      final restart = LinuxStore(dataHome: tmp.path);
      expect(
        await restart.verifiedShortcut(gram.id, game.executable),
        launcher,
      );
      final result = await Process.run(
        '${File(launcher).parent.path}/files/${game.executable}',
        [
          '--headless',
          '--xr-mode',
          'off',
          '--verbose',
          '--fixed-fps',
          '60',
          '--quit-after',
          '120',
        ],
        environment: {'HOME': tmp.path, 'XDG_DATA_HOME': tmp.path},
      );
      expect(result.exitCode, 0);
      expect(result.stdout, contains('scripts/Main.gdc'));
      expect(result.stdout, contains('Main.tscn'));
      expect(result.stdout, isNot(contains('SCRIPT ERROR:')));
      expect(result.stderr, isNot(contains('SCRIPT ERROR:')));
      expect(save.readAsStringSync(), saved);
      expect(client.seen.where((u) => u.host == 'github.com'), hasLength(1));
      expect(client.seen.any((u) => u.host == 'api.github.com'), isFalse);
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
