import 'dart:async';
import 'dart:convert';
import 'dart:io' hide Link;
import 'package:core_app/platform/catalog_link.dart';
import 'package:core_app/data/lan_target.dart';

import 'package:core_app/data/core_updater.dart';
import 'package:core_app/data/deck_updates.dart';
import 'package:core_app/data/update_queue.dart';
import 'package:core_app/platform/linux_self_update.dart';
import 'package:core_app/data/linux_download.dart';
import 'package:core_app/data/github.dart';
import 'package:core_app/ui/theme.dart';
import 'package:core_app/data/library.dart';
import 'package:core_app/data/linux_game.dart';
import 'package:core_app/domain/project.dart';
import 'package:core_app/platform/device.dart';
import 'package:core_app/platform/linux_store.dart';
import 'package:core_app/platform/steam_library.dart';
import 'package:core_app/ui/linux_home.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'virtual_controller.dart';

const project = Project(
  id: 'fixture',
  name: 'Test game',
  description: 'Game install fixture.',
  repository: 'owner/game',
  linuxX64: {
    'schema': 1,
    'asset': 'Game-{version}-Linux-x86_64.tar.gz',
    'executable': 'Test/game',
    'files': ['Test/game.pck'],
    'private': true,
  },
);

class _Steam extends SteamLibrary {
  String result = SteamLibrary.deferred;
  final requests = <String>[];
  @override
  List<String> accounts() => ['123', '456'];
  @override
  Future<String> sync(String account, List<Project> projects) async {
    requests.add(account);
    return result;
  }
}

class _OddStable extends _Installed {
  @override
  Future<Map<String, dynamic>?> localEntry(String id) async => {
    'version': '1.6.0',
    'dev': false,
    'digest':
        'sha256:a196b43e4af7b9a03db6b1046ae285d401f81a887b2e366c8ce819c8231a5b46',
  };
}

class _Installed extends LinuxStore {
  _Installed({this.exited});
  final Completer<int>? exited;

  @override
  Future<Map<String, dynamic>?> localEntry(String id) async => {
    'version': '1.0.0',
    'dev': false,
    'digest': 'sha256:${'0' * 64}',
  };
  bool busy = false;
  @override
  Future<bool> running(String id) async => busy;
  int plays = 0;
  @override
  Future<int> launch(String id, String executable) async {
    plays++;
    if (exited != null) return exited!.future;
    return 0;
  }
}

class _ManagedCore extends LinuxSelfUpdate {
  @override
  Future<String?> currentVersion() async => '0.1.0-dev.8';
  @override
  Future<String?> currentSha() async => 'a' * 40;
  @override
  Future<bool> pending() async => false;
}

class _Transfer extends _DeckCore {
  final stopped = Completer<void>();
  int starts = 0, stops = 0;
  @override
  bool downloading = false;

  @override
  Future<void> update() async {
    starts++;
    downloading = true;
    bytes = 2500000;
    notifyListeners();
    await stopped.future;
    downloading = false;
    notifyListeners();
  }

  @override
  void cancel() {
    stops++;
    if (!stopped.isCompleted) stopped.complete();
  }
}

class _DeckCore extends _Update {
  _DeckCore() : super(installer: _ManagedCore());
  @override
  Future<void> check() async {}
}

class _Update extends CoreUpdater {
  _Update({super.installer}) : super(cache: Directory.systemTemp);
  @override
  Future<void> start() async {
    current = 'a' * 40;
    offer = LinuxBuild(
      version: '0.1.0-dev.9',
      dev: true,
      digest: 'sha256:${'a' * 64}',
      size: 10000000,
    );
    notifyListeners();
  }

  @override
  Future<void> update() async {
    pending = true;
    notifyListeners();
  }
}

void main() {
  if (!LinuxStore.supported) return;
  var version = '1.0.0';
  var offline = false;
  var corrupt = false;
  var body = <int>[1];
  Future<Library> library({List<String>? paths}) async {
    SharedPreferences.setMockInitialValues({});
    final github = GitHub(
      client: MockClient((r) async {
        paths?.add(r.url.path);
        if (offline) throw const SocketException('offline');
        if (r.url.path.endsWith('/releases')) {
          return http.Response(
            jsonEncode([
              {
                'tag_name': 'v$version',
                'target_commitish': 'a' * 40,
                'prerelease': false,
                'assets': [
                  {
                    'id': 42,
                    'size': body.length,
                    'digest': 'sha256:${sha256.convert(body)}',
                    'name': 'Game-$version-Linux-x86_64.tar.gz',
                  },
                ],
              },
            ]),
            200,
          );
        }
        expect(r.url.path, '/repos/owner/game/releases/assets/42');
        expect(r.headers['authorization'], 'Bearer fixture');
        return http.Response.bytes(corrupt ? [0, ...body.skip(1)] : body, 200);
      }),
    )..token = 'fixture';
    return Library(
      preferences: await SharedPreferences.getInstance(),
      github: github,
      device: Device(),
    );
  }

  test(
    'Linux public revision offers the pinned delta and updates the matching private base once',
    () async {
      final entries =
          jsonDecode(File('assets/catalog.json').readAsStringSync()) as List;
      final original = Project.fromJson(
        entries.singleWhere((e) => e['id'] == 'shadow-strike-arena'),
      );
      final p = original.linuxReleaseProject;
      final pin = p.distribution!;
      expect(original.repository, 'khonager/ShadowStrikeArena');
      expect(original.distribution, isNull);
      expect(p.repository, 'khonager/core');
      final release = Release({
        'tag_name': pin['tag'],
        'draft': false,
        'prerelease': true,
        'target_commitish': pin['sha'],
        'html_url': '${p.githubUrl}/releases/tag/${pin['tag']}',
        'assets': [
          {...pin, 'state': 'uploaded'},
        ],
      });
      expect(p.includesRelease(release), isTrue);
      LinuxBuild? select(bool dev) =>
          LinuxBuild.latest(p, [release], dev, Directory.systemTemp);
      expect(select(false), isNull);
      SharedPreferences.setMockInitialValues({});
      final lib = Library(
        preferences: await SharedPreferences.getInstance(),
        github: GitHub(),
        device: Device(),
      );
      addTearDown(lib.dispose);
      final game = LinuxGame(lib, original)
        ..dev = true
        ..offer = select(true);
      addTearDown(game.dispose);
      expect(game.needsAccess, isFalse);
      expect(LinuxGame.label(game.offer!.version), '0.5.2');
      game.installed = {
        'dev': true,
        'version': '0.4.1',
        'digest': original.linuxX64!['nativeTar']['digest'],
      };
      expect(game.canInstall, isTrue);
      game.installed!['version'] = '0.4.1+fx.1';
      expect(game.canInstall, isTrue);
      game.installed!['version'] = '0.5.0';
      expect(game.canInstall, isTrue);
      expect(
        game.offer!.deltaDigest,
        'sha256:cfdd9a088c8e4bd30ce7e4cd68292ba1943992ba763265241d472a04ea2b22ad',
      );
      game.installed!['version'] = '0.5.1';
      expect(game.canInstall, isTrue);
      game.installed!['version'] = '0.5.2';
      expect(game.canInstall, isFalse);
      game.installed!['version'] = '0.6.0';
      expect(game.canInstall, isFalse);
      game.installed!['digest'] = pin['digest'];
      expect(game.canInstall, isFalse);
      release.json['assets'][0]['id'] = 1;
      expect(select(true), isNull);
    },
  );
  test(
    'public releases and downloads ignore private credentials and preserve the offer on rate limit',
    () async {
      final temp = await Directory.systemTemp.createTemp('core-public-test-');
      addTearDown(() => temp.delete(recursive: true));
      final data = [1, 2, 3];
      final digest = 'sha256:${sha256.convert(data)}';
      final gameProject = Project(
        id: 'public',
        name: 'Public',
        description: '',
        repository: 'owner/public',
        linuxX64: {...project.linuxX64!, 'private': false},
      );
      SharedPreferences.setMockInitialValues({});
      var checks = 0;
      final lib = Library(
        preferences: await SharedPreferences.getInstance(),
        github: GitHub(
          client: MockClient((request) async {
            expect(request.headers['Authorization'], isNull);
            if (request.url.path.endsWith('/releases/assets/42')) {
              return http.Response.bytes(data, 200);
            }
            expect(request.url.path, '/repos/owner/public/releases');
            if (checks++ > 0) {
              return http.Response('', 429, headers: {'retry-after': '120'});
            }
            return http.Response(
              jsonEncode([
                {
                  'tag_name': 'v1.2.3',
                  'prerelease': false,
                  'assets': [
                    {
                      'name': 'Game-1.2.3-Linux-x86_64.tar.gz',
                      'digest': digest,
                      'size': 3,
                      'id': 42,
                    },
                  ],
                },
              ]),
              200,
            );
          }),
        )..token = 'private-session',
        device: Device(),
      );
      addTearDown(lib.dispose);
      lib.github.restoreRateLimit(
        DateTime.now().add(const Duration(minutes: 2)),
      );
      final game = LinuxGame(
        lib,
        gameProject,
        store: _Installed(),
        cache: temp,
        offline: temp,
      );
      addTearDown(game.dispose);
      await game.refresh();
      expect(game.canInstall, isTrue);
      await game.refresh(force: false);
      expect(checks, 1);
      await game.refresh();
      expect(game.notice, contains('limiting'));
      expect(game.offer?.digest, digest);
      await game.refresh();
      expect(checks, 2);
      final archive = await LinuxDownload(
        lib.releaseSource(gameProject),
        temp,
      ).fetch(gameProject, game.offer!, (_) {});
      expect(await archive.readAsBytes(), data);
    },
  );

  test(
    'Devices uses local installer, refuses changed files and launches after approval',
    () async {
      offline = corrupt = false;
      final tmp = await Directory.systemTemp.createTemp('devices-install-');
      addTearDown(() => tmp.delete(recursive: true));
      final dir = await Directory('${tmp.path}/Test').create();
      await File('/usr/bin/true').copy('${dir.path}/game');
      final lib = await library();
      addTearDown(lib.dispose);
      final game = LinuxGame(
        lib,
        Project(
          id: 'riverfold-currents',
          name: project.name,
          description: project.description,
          repository: project.repository,
          linuxX64: project.linuxX64,
        ),
        store: LinuxStore(dataHome: tmp.path),
        cache: Directory('${tmp.path}/cache'),
      );
      addTearDown(game.dispose);
      Future<void> release(String next) async {
        version = next;
        await File('${dir.path}/game.pck').writeAsString('GDPC$version');
        expect(
          (await Process.run('tar', [
            '-czf',
            'file.tar.gz',
            'Test',
          ], workingDirectory: tmp.path)).exitCode,
          0,
        );
        body = await File('${tmp.path}/file.tar.gz').readAsBytes();
        await game.refresh();
      }

      final a = await DeviceKeys.ephemeral(), b = await DeviceKeys.ephemeral();
      final host = Exchange(a, loop: true), guest = Exchange(b, loop: true);
      final port = Completer<int>();
      final ip = InternetAddress.loopbackIPv4;
      final h = host.run(ip, null, port.complete);
      final g = await guest.run(ip, await port.future, (_) {});
      final r = await h;
      expect(r.match, g.match);
      expect(r.code, b.code);
      expect(g.code, a.code);
      Future<Pairing> pair(DeviceKeys k, String code) async {
        final map = <String, String?>{};
        final p = Pairing(k, code, (key) async => map[key], (key, v) async {
          map[key] = v;
        });
        await p.enable(Permission.values.toSet(), (x, y, z) async => true);
        return p;
      }

      final receiver = await pair(a, r.code), sender = await pair(b, g.code);
      bool approve = false;
      final target = deckTarget(game, (who, p, i, v) async => approve);
      Future<Receipt> request(Permission action) async {
        final ready = Completer<int>();
        final waiting = Link(
          receiver,
          loopback: true,
        ).receive(ip, target, ready.complete);
        final reply = await Link(sender, loopback: true).request(
          ip,
          await ready.future,
          (platform, dev, menu) async {
            expect(dev, false);
            expect(platform, System.linux);
            return menu.singleWhere(
              (o) => o.item == Item.currents && o.action == action,
            );
          },
        );
        await waiting;
        for (var j = 0; game.locked && j < 300; j++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        expect(game.locked, false);
        return reply;
      }

      Future<String?> recheck() async {
        final ready = Completer<int>();
        final waiting = Link(
          receiver,
          loopback: true,
        ).receive(ip, target, ready.complete);
        final result = await Link(
          sender,
          loopback: true,
        ).checkPending(ip, await ready.future);
        await waiting;
        return result;
      }

      await release('1.0.0');
      expect(await request(Permission.install), Receipt.declined);
      expect(sender.pending, isNull);
      expect(game.installed, isNull);
      approve = true;
      expect(await request(Permission.install), Receipt.queued);
      expect(game.installed?['version'], '1.0.0', reason: game.problem);
      expect(sender.pending!.offer.version, '1.0.0');
      expect(await recheck(), '1.0.0');
      expect(sender.pending, isNull);
      final save = File('${tmp.path}/save.dat')..writeAsStringSync('keep');
      await release('2.0.0');
      corrupt = true;
      expect(await request(Permission.update), Receipt.queued);
      expect(game.installed?['version'], '1.0.0');
      expect(game.problem, isNotNull);
      corrupt = false;
      await game.refresh();
      expect(await recheck(), '1.0.0');
      expect(sender.pending!.offer.version, '2.0.0');
      expect(save.readAsStringSync(), 'keep');
      sender.dismissPending();
      expect(await request(Permission.update), Receipt.queued);
      expect(game.installed?['version'], '2.0.0', reason: game.problem);
      expect(await recheck(), '2.0.0');
      expect(sender.pending, isNull);
      expect(save.readAsStringSync(), 'keep');
      expect(await request(Permission.launch), Receipt.launchRequested);
      expect(game.problem, isNull);
      await receiver.disable();
      await sender.disable();
    },
  );
  test(
    'private release to native play, corrupt update, retry and offline restart',
    () async {
      version = '1.0.0';
      final tmp = await Directory.systemTemp.createTemp(
        'core-private-release-',
      );
      addTearDown(() => tmp.delete(recursive: true));
      final dir = await Directory('${tmp.path}/Test').create();
      await File('/usr/bin/true').copy('${dir.path}/game');
      Future<void> makeRelease() async {
        await File('${dir.path}/game.pck').writeAsString('GDPC$version');
        final result = await Process.run('tar', [
          '-czf',
          'asset.tar.gz',
          'Test',
        ], workingDirectory: tmp.path);
        expect(result.exitCode, 0);
        body = await File('${tmp.path}/asset.tar.gz').readAsBytes();
      }

      final lib = await library();
      addTearDown(lib.dispose);
      final store = LinuxStore(dataHome: tmp.path);
      LinuxGame create() => LinuxGame(
        lib,
        project,
        store: store,
        cache: Directory('${tmp.path}/cache'),
      );
      final game = create();
      await makeRelease();
      await game.refresh();
      expect(game.canInstall, isTrue);
      await game.install();
      expect(game.installed?['version'], version, reason: game.problem);
      expect(game.installed?['sha'], 'a' * 40);
      version = '2.0.0';
      await makeRelease();
      await game.refresh();
      expect(game.canInstall, isTrue);
      final updater = _DeckCore();
      await updater.start();
      addTearDown(updater.dispose);
      final queue = UpdateQueue(
        DeckUpdates([game], updater),
        (_, _, _) async => false,
      );
      addTearDown(queue.dispose);
      await queue.scan(refresh: false);
      expect(queue.rows.map((r) => r.item.id), ['fixture', 'core']);
      corrupt = true;
      await queue.start();
      expect(queue.rows.first.stage, UpdateStage.failed);
      expect(updater.pending, isFalse);
      expect(game.problem, isNotNull);
      expect(game.installed?['version'], '1.0.0');
      corrupt = false;
      await queue.start();
      expect(queue.rows.first.stage, UpdateStage.done);
      expect(queue.rows.last.stage, UpdateStage.restart);
      expect(updater.pending, isTrue);
      await queue.scan(refresh: false);
      expect(queue.rows, isEmpty);
      expect(game.installed?['version'], version, reason: game.problem);
      game.dispose();
      offline = true;
      final restarted = create();
      await restarted.refresh();
      expect(restarted.installed?['version'], version);
      await restarted.play();
      expect(restarted.problem, isNull);
      await restarted.uninstall();
      expect(restarted.installed, isNull);
      restarted.dispose();
      offline = false;
    },
  );

  testWidgets(
    'Deck Odd Shift preview requires a user-approved channel switch',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final catalog =
          jsonDecode(File('assets/catalog.json').readAsStringSync()) as List;
      final odd = Project.fromJson(
        catalog.singleWhere((p) => p['id'] == 'odd-shift'),
      );
      final requests = <Uri>[];
      SharedPreferences.setMockInitialValues({
        'release.development.odd-shift': true,
      });
      final lib = Library(
        preferences: await SharedPreferences.getInstance(),
        github: GitHub(
          client: MockClient((r) async {
            requests.add(r.url);
            return http.Response('{}', 429);
          }),
        ),
        device: Device(),
      );
      addTearDown(lib.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: GameLibrary(
            library: lib,
            projects: [odd],
            store: _OddStable(),
            updater: _Update(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(requests, isEmpty);
      expect(find.textContaining('Switch to 1.7.0-dev.1'), findsOneWidget);
      await tester.tap(find.text('Stable'));
      await tester.pumpAndSettle();
      expect(lib.prefersDevelopment(odd), isFalse);
      expect(
        requests.single.path,
        '/repos/khonager/core/releases/tags/odd-shift-1.6.0',
      );
      expect(find.text('Switch build'), findsNothing);
      await tester.tap(find.text('Development'));
      await tester.pumpAndSettle();
      expect(lib.prefersDevelopment(odd), isTrue);
      expect(find.textContaining('GitHub is limiting'), findsNothing);
      await tester.tap(find.text('Switch build'));
      await tester.pumpAndSettle();
      expect(find.text('Switch release channel?'), findsOneWidget);
      expect(find.textContaining('Development 1.7.0-dev.1'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Installed  1.6.0'), findsOneWidget);
      expect(find.text('Play'), findsOneWidget);
      expect(requests, hasLength(1));
    },
  );

  testWidgets(
    'Deck detail rechecks only the selected installed game without installing',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      version = '1.0.0';
      addTearDown(() => version = '1.0.0');
      final paths = <String>[];
      final lib = await library(paths: paths);
      addTearDown(lib.dispose);
      final store = _Installed();
      const other = Project(
        id: 'second',
        name: 'Z game',
        description: 'Second installed fixture.',
        repository: 'owner/other',
        linuxX64: {
          'schema': 1,
          'asset': 'Game-{version}-Linux-x86_64.tar.gz',
          'executable': 'Test/game',
          'files': ['Test/game.pck'],
          'private': true,
        },
      );
      await tester.pumpWidget(
        MaterialApp(
          home: GameLibrary(
            library: lib,
            projects: const [project, other],
            store: store,
            updater: _Update(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Play'), findsOneWidget);
      expect(paths, contains('/repos/owner/other/releases'));
      for (final next in ['1.0.0', '2.0.0']) {
        paths.clear();
        version = next;
        await tester.tap(find.text('Refresh'));
        await tester.pumpAndSettle();
        expect(paths, ['/repos/owner/game/releases']);
        expect(
          find.text(
            next == '1.0.0'
                ? 'Checked Stable. No newer version found.'
                : 'Checked Stable. Update available.',
          ),
          findsOneWidget,
        );
        expect(find.text('Play'), findsOneWidget);
        expect(store.plays, 0);
      }
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('Play survives a held release check and a late Steam unlock', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final response = Completer<http.Response>();
    final exited = Completer<int>();
    final store = _Installed(exited: exited)..busy = true;
    SharedPreferences.setMockInitialValues({});
    final github = GitHub(client: MockClient((_) => response.future))
      ..token = 'fixture';
    final lib = Library(
      preferences: await SharedPreferences.getInstance(),
      github: github,
      device: Device(),
    );
    addTearDown(lib.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: GameLibrary(
          library: lib,
          projects: const [project],
          store: store,
          updater: _Update(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Play'), findsNothing);
    store.busy = false;
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('Play'), findsOneWidget);
    await tester.tap(find.text('Play'));
    await tester.pump();
    expect(store.plays, 1);
    expect(response.isCompleted, isFalse);
    exited.complete(0);
    await tester.pumpAndSettle();
    expect(find.text('Play'), findsOneWidget);
    response.complete(http.Response('rate limited', 429));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(store.plays, 2);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test(
    'Offline and stale metadata never replace the local Play target',
    () async {
      offline = true;
      addTearDown(() => offline = false);
      final lib = await library();
      addTearDown(lib.dispose);
      final store = _Installed();
      final game = LinuxGame(lib, project, store: store);
      addTearDown(game.dispose);
      game.installed = {'version': '9.0.0', 'dev': true, 'digest': 'stale'};
      await game.refresh();
      expect(game.installed?['version'], '1.0.0');
      expect(game.locked, isFalse);
      await game.play();
      expect(store.plays, 1);
      expect(game.locked, isFalse);
    },
  );

  testWidgets(
    'Steam registration waits for account choice and remembers it on restart',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final lib = await library();
      addTearDown(lib.dispose);
      final steam = _Steam();
      Future<void> open() async {
        await tester.pumpWidget(
          MaterialApp(
            home: GameLibrary(
              library: lib,
              projects: const [project],
              store: _Installed(),
              updater: _Update(),
              steam: steam,
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await open();
      expect(steam.requests, isEmpty);
      await tester.tap(find.text('Steam library'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Enable for account 456'));
      await tester.pumpAndSettle();
      expect(find.text(SteamLibrary.deferred), findsOneWidget);
      expect(steam.requests, ['456']);
      await tester.pumpWidget(const SizedBox.shrink());
      await open();
      expect(steam.requests, ['456', '456']);
      await tester.tap(find.text('Steam library'));
      await tester.pumpAndSettle();
      steam.result = SteamLibrary.review;
      await tester.tap(find.text('Sync account 456'));
      await tester.pumpAndSettle();
      expect(find.text('Keep both'), findsOneWidget);
      await tester.tap(find.text('Show how to hide one'));
      await tester.pumpAndSettle();
      expect(find.textContaining('/elemental/current/launch'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Steam library'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Turn off auto-add'));
      await tester.pumpAndSettle();
      expect(lib.preferences.get(SteamLibrary.preference), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'Deck controls select Play, updates and per-game channels at 1280×800',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      version = '2.0.0';
      final store = _Installed();
      final lib = await library();
      addTearDown(lib.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: GameLibrary(
            library: lib,
            projects: const [project],
            store: store,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Update'), findsOneWidget);
      expect(find.text('Play'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(store.plays, 1);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      final focus = FocusManager.instance.primaryFocus!.context!;
      expect(
        find.ancestor(
          of: find.byWidget(focus.widget),
          matching: find.widgetWithText(FilledButton, 'Update'),
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Development'));
      await tester.pumpAndSettle();
      expect(lib.prefersDevelopment(project), isTrue);
      expect(find.text('Update'), findsNothing);
      expect(find.text('Play'), findsOneWidget);
      await tester.tap(find.text('Stable'));
      await tester.pumpAndSettle();
      expect(find.text('Update'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('Deck Devices opens symmetric LAN screen off at 1280x800', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final entries =
        jsonDecode(File('assets/catalog.json').readAsStringSync()) as List;
    final eos = Project.fromJson(
      entries.singleWhere((p) => p['id'] == 'elemental'),
    );
    final lib = await library();
    addTearDown(lib.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: GameLibrary(
          library: lib,
          projects: [eos],
          store: _Installed(),
          updater: _Update(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Devices'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pair phone, tablet or Deck'));
    await tester.pumpAndSettle();
    expect(find.text('LAN off'), findsOneWidget);
    expect(find.text('Receive once'), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets(
    'Running Core at 26 percent lets the Deck queue EOS and Update all',
    (t) async {
      t.view.physicalSize = const Size(1280, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final lib = await library();
      addTearDown(lib.dispose);
      version = '1.0.0';
      await t.pumpWidget(
        MaterialApp(
          theme: coreTheme(),
          home: GameLibrary(
            projects: const [project],
            library: lib,
            store: _Installed(),
            updater: _DeckCore(),
          ),
        ),
      );
      await t.pumpAndSettle();
      final dynamic home = t.state(find.byType(GameLibrary));
      final UpdateQueue q = home.queue;
      final gate = Completer<void>();
      final order = <String>[];
      UpdateRow fixture(String id, String title, {bool self = false}) =>
          UpdateRow(
            UpdateItem(
              id: id,
              title: title,
              installed: self ? '0.1.0-dev.79' : '0.66.3',
              version: self ? '0.1.0-dev.82' : '0.66.6',
              development: true,
              binding: id,
              self: self,
              apply: (run) async {
                order.add(id);
                if (self) {
                  run.report(
                    'Downloading…',
                    progress: 0.26,
                    cancel: gate.complete,
                  );
                  await gate.future;
                  return UpdateResult.restart;
                }
                return UpdateResult.installed;
              },
            ),
          );
      final eos = fixture('elemental', 'Elements of Survival');
      final core = fixture('core', 'Core', self: true);
      final other = fixture('odd', 'Odd Shift');
      q.rows = [eos, other, core];
      final done = q.start(core);
      await t.tap(find.text('Updates'));
      await t.pumpAndSettle();
      expect(find.textContaining('26%'), findsOneWidget);
      final action = find.widgetWithText(FilledButton, 'Update').first;
      expect(t.widget<FilledButton>(action).onPressed, isNotNull);
      expect(find.text('Update all'), findsOneWidget);
      var controllerAvailable = false;
      await withVirtualController(t, (button, _) async {
        controllerAvailable = true;
        Future<void> press(int index) async {
          button(index, 1);
          await t.pump(const Duration(milliseconds: 35));
          button(index, 0);
          await t.pumpAndSettle();
        }

        expect(Focus.of(t.element(find.text('Update').first)).hasFocus, isTrue);
        await press(0);
        expect(eos.stage, UpdateStage.queued);
        expect(other.stage, UpdateStage.ready);
        expect(find.text('Queued'), findsOneWidget);
        expect(Focus.of(t.element(find.text('Update'))).hasFocus, isTrue);
        await press(11);
        await press(11);
        expect(Focus.of(t.element(find.text('Update all'))).hasFocus, isTrue);
        await press(0);
        expect(other.stage, UpdateStage.queued);
        expect(find.text('Update all'), findsOneWidget);
        await q.start();
        expect(order, ['core']);
        await press(1);
        await t.pumpAndSettle();
        expect(find.text('Steam library'), findsOneWidget);
      });
      // The Android runner has no SDL. Exercise the same controls by touch
      // before checking the queue, even when the virtual pad is unavailable.
      if (!controllerAvailable) {
        await t.tap(action);
        await t.pumpAndSettle();
        expect(eos.stage, UpdateStage.queued);
        await t.tap(find.text('Update all'));
        await t.pumpAndSettle();
        expect(other.stage, UpdateStage.queued);
        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
      }
      gate.complete();
      await done;
      expect(order, ['core', 'elemental', 'odd']);
      expect(core.stage, UpdateStage.restart);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );
  test(
    'Deck queues once, respects cancel while waiting, retries and stages Core last',
    () async {
      final updater = _DeckCore();
      final q = UpdateQueue(
        DeckUpdates([], updater),
        (_, _, _) async => false,
        allowAppend: true,
      );
      addTearDown(q.dispose);
      addTearDown(updater.dispose);
      final gate = Completer<void>();
      final order = <String>[];
      var fail = true;
      UpdateRow job(String id) => UpdateRow(
        UpdateItem(
          id: id,
          title: id,
          installed: '1',
          version: '2',
          binding: id,
          development: true,
          self: id == 'core',
          apply: (run) async {
            order.add(id);
            if (id == 'a') {
              run.report(
                'Waiting for network…',
                progress: 0.26,
                cancel: gate.complete,
              );
              await gate.future;
            }
            if (id == 'b' && fail) throw const UpdateFailure('Offline');
            return id == 'core' ? UpdateResult.restart : UpdateResult.installed;
          },
        ),
      );
      final a = job('a'), b = job('b'), c = job('c'), core = job('core');
      q.rows = [a, b, c, core];
      final done = q.start(a);
      await q.start(core);
      await q.start(c);
      q.cancel(c);
      await q.start();
      await q.start();
      expect(order, ['a']);
      expect(a.label, contains('26%'));
      expect(c.stage, UpdateStage.cancelled);
      gate.complete();
      await done;
      expect(order, ['a', 'b']);
      expect(b.stage, UpdateStage.failed);
      expect(core.stage, UpdateStage.ready);
      fail = false;
      await q.start();
      expect(order, ['a', 'b', 'b', 'c', 'core']);
      expect(core.stage, UpdateStage.restart);
      expect(q.count, 0);
    },
  );
  for (final inList in [true, false]) {
    testWidgets(
      'Deck Core download remains shared across gamepad Back and Updates (list first $inList)',
      (t) async {
        t.view.physicalSize = const Size(1280, 800);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        final lib = await library();
        addTearDown(lib.dispose);
        final updater = _Transfer();
        version = '1.0.0';
        await t.pumpWidget(
          MaterialApp(
            theme: coreTheme(),
            home: GameLibrary(
              projects: const [project],
              library: lib,
              store: _Installed(),
              updater: updater,
            ),
          ),
        );
        await t.pumpAndSettle();
        Future<void> press(String label) async {
          final button = find.text(label).first;
          await t.ensureVisible(button);
          await t.tap(button);
          await t.pumpAndSettle();
        }

        if (inList) {
          await press('Updates');
        } else {
          await t.ensureVisible(find.text('Core').last);
          await t.tap(find.text('Core').last);
          await t.pumpAndSettle();
        }
        await press(inList ? 'Update' : 'Update Core');
        expect(find.textContaining('25%'), findsOneWidget);
        if (inList) {
          await t.sendKeyEvent(LogicalKeyboardKey.gameButtonB);
          await t.pumpAndSettle();
          expect(find.text('Steam library'), findsOneWidget);
          await t.ensureVisible(find.text('Core').last);
          await t.tap(find.text('Core').last);
          await t.pumpAndSettle();
        } else {
          await t.sendKeyEvent(LogicalKeyboardKey.gameButtonB);
          await t.pumpAndSettle();
          await press('Updates');
        }
        expect(updater.starts, 1);
        expect(updater.stops, 0);
        expect(find.textContaining('25%'), findsOneWidget);
        await press('Cancel');
        expect(updater.stops, 1);
        expect(updater.starts, 1);
        await t.pumpWidget(const SizedBox.shrink());
      },
    );
  }
  testWidgets(
    'Deck sidebar opens Updates and gamepad activates the focused update',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final lib = await library();
      addTearDown(lib.dispose);
      version = '1.0.0';
      final updater = _DeckCore();
      await tester.pumpWidget(
        MaterialApp(
          theme: coreTheme(),
          home: GameLibrary(
            projects: const [project],
            library: lib,
            store: _Installed(),
            updater: updater,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Updates'));
      await tester.pumpAndSettle();
      expect(find.text('Update all'), findsOneWidget);
      expect(find.text('0.1.0-dev.8 to 0.1.0-dev.9'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.gameButtonA);
      await tester.pumpAndSettle();
      expect(find.text('Ready on restart'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.gameButtonB);
      await tester.pumpAndSettle();
      expect(find.text('Steam library'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('Core theme and catalog update stay keyboard accessible', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final lib = await library();
    addTearDown(lib.dispose);
    final update = _DeckCore();
    await tester.pumpWidget(
      MaterialApp(
        theme: coreTheme(),
        home: GameLibrary(
          projects: const [project],
          library: lib,
          store: _Installed(),
          updater: update,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      Theme.of(tester.element(find.text('Core').first)).scaffoldBackgroundColor,
      CoreColors.background,
    );
    expect(find.byType(VerticalDivider), findsOneWidget);
    expect(find.text('Update Core'), findsNothing);
    await tester.ensureVisible(find.text('Core').last);
    await tester.tap(find.text('Core').last);
    await tester.pumpAndSettle();
    expect(find.text('Update Core'), findsOneWidget);
    for (int i = 0; i < 18; i++) {
      final context = FocusManager.instance.primaryFocus!.context!;
      if (find
          .ancestor(
            of: find.byWidget(context.widget),
            matching: find.widgetWithText(FilledButton, 'Update Core'),
          )
          .evaluate()
          .isNotEmpty) {
        break;
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
    }
    expect(update.pending, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(update.pending, isTrue);
    expect(find.text('Close to update'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.gameButtonB);
    await tester.pumpAndSettle();
    expect(find.text('Play'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'SDL A plays the focused game and restores D-pad and B navigation after exit',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      version = '2.0.0';
      final exited = Completer<int>();
      final store = _Installed(exited: exited);
      final lib = await library();
      addTearDown(lib.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: GameLibrary(
            library: lib,
            projects: const [project],
            store: store,
          ),
        ),
      );
      void expectFocus(String label) {
        final focus = FocusManager.instance.primaryFocus!.context!;
        expect(
          find.ancestor(
            of: find.byWidget(focus.widget),
            matching: find.widgetWithText(FilledButton, label),
          ),
          findsOneWidget,
          reason: 'Expected focus on $label',
        );
      }

      try {
        await tester.pumpAndSettle();
        await withVirtualController(tester, (idle, _) async {
          await withVirtualController(tester, (button, axis) async {
            Future<void> tap(int index) async {
              button(index, 1);
              await tester.pump(const Duration(milliseconds: 25));
              button(index, 0);
              await tester.pump(const Duration(milliseconds: 25));
            }

            expectFocus('Play');
            axis(0, -26000);
            await tester.pump(const Duration(milliseconds: 25));
            axis(0, 0);
            await tester.pumpAndSettle();
            expectFocus('Test game');
            await tap(14);
            await tester.pumpAndSettle();
            expectFocus('Play');
            await tap(14);
            await tap(14);
            await tester.pumpAndSettle();
            expectFocus('Remove');
            await tap(0);
            await tester.pumpAndSettle();
            expect(find.text('Remove Test game?'), findsOneWidget);
            await tap(1);
            await tester.pumpAndSettle();
            expect(find.text('Remove Test game?'), findsNothing);
            expectFocus('Play');
            idle(0, 1);
            await tap(0); // mirrored A
            expect(store.plays, 1);
            expect(find.text('Play'), findsNothing);
            expect(find.text('Update'), findsNothing);
            await tap(0); // Core must ignore input while the game owns the pad.
            expect(store.plays, 1);
            idle(0, 0);
            exited.complete(0);
            await tester.pumpAndSettle();
            expectFocus('Play');
            await tap(14); // D-pad right
            await tester.pumpAndSettle();
            expectFocus('Update');
            await tap(1); // B
            await tester.pumpAndSettle();
            expectFocus('Play');
            expect(store.plays, 1);
          });
        });
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
      }
    },
  );
}
