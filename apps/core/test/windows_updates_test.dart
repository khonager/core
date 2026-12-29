import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:core_app/ui/windows_install.dart';
import 'package:core_app/main.dart' show CoreApp;
import 'package:material_ui/material_ui.dart';

import 'package:core_app/data/game_catalog.dart';
import 'package:core_app/data/github.dart';
import 'package:core_app/data/library.dart';
import 'package:core_app/data/linux_download.dart' show LinuxBuild;
import 'package:core_app/data/update_queue.dart';
import 'package:core_app/data/windows_games.dart';
import 'package:core_app/data/windows_updates.dart';
import 'package:core_app/domain/project.dart';
import 'package:core_app/platform/catalog_link.dart' show Item;
import 'package:core_app/platform/device.dart';
import 'package:core_app/platform/linux_archive.dart' show extractGame;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _PC extends Device {
  @override
  bool get android => false;
  @override
  bool get windows => true;
  @override
  bool get linux => false;
  @override
  bool get windowsX64 => supported;
  bool supported = true;
}

// Keep the real catalog resolver. Only simulate verified local files and the
// transfer, including installLocal's failure-as-status behavior.
class _Managed extends WindowsGames {
  _Managed(super.library);
  final versions = <Item, String>{Item.odd: '1.5.0'};
  final calls = <String>[];
  bool fail = false;
  bool stop = false;
  Completer<void>? blocked;
  final started = Completer<void>();
  Item? inspecting;
  @override
  bool get busy =>
      blocked != null && !blocked!.isCompleted && started.isCompleted;
  @override
  double? get progress => 0.25;
  @override
  File? get verifiedExecutable => File('${inspecting!.name}.exe');

  @override
  Future<String?> installed(Item item) async {
    inspecting = item;
    return versions[item];
  }

  @override
  Future<void> installLocal(Project p, {LinuxBuild? approved}) async {
    final item = WindowsGames.localItem(p)!;
    final guard = updateGuard!;
    if (!guard(versions[item], verifiedExecutable)) throw StateError('Veto');
    calls.add(p.id);
    if (!started.isCompleted) started.complete();
    status = 'Downloading…';
    notifyListeners();
    if (blocked != null) await blocked!.future;
    if (stop || fail || !guard(versions[item], verifiedExecutable)) return;
    versions[item] = approved!.version;
  }

  @override
  void cancel() {
    stop = true;
    if (blocked?.isCompleted == false) blocked!.complete();
  }
}

void main() {
  late Library library;
  late _PC pc;
  late _Managed games;
  late UpdateQueue queue;
  late Set<String> busy;
  late List<Uri> requested;
  Project app(String id) => library.projects.singleWhere((p) => p.id == id);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    requested = [];
    final client = MockClient((request) async {
      requested.add(request.url);
      return http.Response('', 503);
    });
    library = Library(
      preferences: prefs,
      github: GitHub(client: client),
      device: pc = _PC(),
      gameCatalog: GameCatalog(
        prefs,
        client,
        File('assets/games-v1.json').readAsStringSync(),
      ),
    );
    addTearDown(library.dispose);
    library.projects =
        (jsonDecode(File('assets/catalog.json').readAsStringSync()) as List)
            .cast<Map<String, dynamic>>()
            .map(Project.fromJson)
            .map((p) => p.windowsReleaseProject)
            .toList();
    games = _Managed(library);
    busy = {};
    queue = UpdateQueue(
      WindowsUpdates(
        library,
        manager: games,
        idle: (exe) => !busy.contains(exe.path),
      ),
      (title, message, action) async => false,
    );
    addTearDown(queue.dispose);
  });

  for (final detailsFirst in [false, true]) {
    testWidgets(
      'Shared Windows update survives navigation (details first $detailsFirst)',
      (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = const Size(1280, 800);
        addTearDown(t.view.resetDevicePixelRatio);
        addTearDown(t.view.resetPhysicalSize);
        final project = app('odd-shift');
        library.projects = [project];
        library.states[project.id] = ProjectState();
        games.blocked = Completer<void>();
        library.updates = queue;
        addTearDown(() {
          library.updates = null;
        });
        if (detailsFirst) {
          await t.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: WindowsInstall(
                  library: library,
                  project: project,
                  manager: games,
                  dev: false,
                ),
              ),
            ),
          );
          await t.pumpAndSettle();
          await t.tap(find.text('Update for Windows'));
          await t.pumpAndSettle();
          expect(games.calls, ['odd-shift']);
        }
        await t.pumpWidget(CoreApp(library: library));
        await t.pumpAndSettle();
        await t.tap(find.text('Updates'));
        await t.pump();
        // Let the setup client's stream finish its offline catalog check.
        await t.runAsync(() => Future<void>.delayed(Duration.zero));
        await t.pumpAndSettle();
        if (!detailsFirst) {
          await t.tap(find.text('Update'));
          await t.pumpAndSettle();
        }
        final running = queue.current;
        expect(running, isNotNull);
        expect(find.textContaining('25%'), findsOneWidget);
        await t.tap(find.text('Library'));
        await t.pumpAndSettle();
        await t.tap(find.text(project.name).first);
        await t.pumpAndSettle();
        expect(queue.current, same(running));
        expect(find.textContaining('25%'), findsOneWidget);
        expect(find.text('Update for Windows'), findsNothing);
        await t.tap(find.text('Cancel'));
        await t.pumpAndSettle();
        expect(games.stop, isTrue);
        expect(games.calls, ['odd-shift']);
        expect(games.versions[Item.odd], '1.5.0');
        expect(queue.rows.single.stage, UpdateStage.cancelled);
      },
    );
  }
  test('only installed upgrades in the selected channel on x64', () async {
    games.versions[Item.shadow] = '0.5.1';
    games.versions[Item.elemental] = '1.0.0';
    games.versions[Item.currents] = '0.0.1'; // no private access
    await queue.scan(refresh: false);
    expect(queue.rows.map((r) => r.item.id), [
      'odd-shift',
      'shadow-strike-arena',
    ]);
    expect(queue.rows.first.item.development, isFalse);
    expect(queue.rows.last.item.development, isTrue);
    await library.rememberChannel(app('shadow-strike-arena'), false);
    await queue.scan(refresh: false);
    expect(queue.rows.single.item.id, 'odd-shift');
    pc.supported = false;
    await queue.scan();
    expect(queue.rows, isEmpty);
    pc.supported = true;
    games.versions[Item.odd] = '1.6.0';
    await queue.scan(refresh: false);
    expect(queue.rows, isEmpty);
    expect(requested, isEmpty);
  });

  test('offline refresh keeps verified offers with a warning', () async {
    await queue.scan();
    expect(requested, hasLength(1));
    expect(queue.warning, contains('Reconnect'));
    expect(queue.rows.single.item.version, '1.6.0');
    expect(games.calls, isEmpty);
  });

  test('channel, installed version and exact release are rechecked', () async {
    final odd = app('odd-shift');
    await queue.scan(refresh: false);
    await library.rememberChannel(odd, true);
    await queue.start();
    expect(queue.rows.single.stage, UpdateStage.failed);
    await library.rememberChannel(odd, false);
    games.versions.clear();
    await queue.start();
    expect(queue.rows.single.stage, UpdateStage.failed);
    games.versions[Item.odd] = '1.5.0';
    final pin = odd.gameDelivery!['windowsX64'] as Map;
    pin['id'] = (pin['id'] as int) + 1;
    await queue.start();
    expect(queue.rows.single.stage, UpdateStage.failed);
    expect(games.calls, isEmpty);
  });

  test('open games disabled, then rechecked before commit', () async {
    busy.add('odd.exe');
    await queue.scan(refresh: false);
    expect(queue.rows.single.item.disabledReason, contains('Close'));
    await queue.start();
    expect(games.calls, isEmpty);
    busy.clear();
    await queue.scan(refresh: false);
    games.blocked = Completer<void>();
    final task = queue.start();
    await games.started.future;
    busy.add('odd.exe');
    games.blocked!.complete();
    await task;
    expect(queue.rows.single.stage, UpdateStage.failed);
    expect(queue.rows.single.message, contains('Close'));
    expect(games.versions[Item.odd], '1.5.0');
    expect(games.updateGuard, isNull);
  });

  test(
    'cancel, network failure and retry use verified post-install state',
    () async {
      games.blocked = Completer<void>();
      await queue.scan(refresh: false);
      final row = queue.rows.single;
      final task = queue.start();
      await games.started.future;
      expect(row.progress, 0.25);
      await queue.start(row);
      expect(games.calls, hasLength(1));
      queue.cancel(row);
      await task;
      expect(row.stage, UpdateStage.cancelled);
      expect(games.stop, isTrue);
      games.stop = false;
      games.fail = true;
      await queue.start(row);
      expect(row.stage, UpdateStage.failed);
      games.fail = false;
      await queue.start(row);
      expect(row.stage, UpdateStage.done);
      expect(games.versions[Item.odd], '1.6.0');
      await queue.scan(refresh: false);
      expect(queue.rows, isEmpty);
    },
  );

  test(
    'native installer refuses a vanished base before first download',
    () async {
      final profile = await Directory.systemTemp.createTemp('core-update-win-');
      addTearDown(() => profile.delete(recursive: true));
      final native = WindowsGames(library, profile: profile);
      addTearDown(native.dispose);
      native.updateGuard = (version, executable) =>
          version == '1.5.0' && executable != null;
      final odd = app('odd-shift');
      await expectLater(
        native.installLocal(odd, approved: native.localOffer(odd, false)),
        throwsStateError,
      );
      expect(requested, isEmpty);
    },
  );

  test(
    'Windows probe rejects a mapped image and leaves idle files unchanged',
    () async {
      final folder = await Directory.systemTemp.createTemp('core-update-win-');
      addTearDown(() => folder.delete(recursive: true));
      final file = File('${folder.path}/Tést.exe');
      expect(windowsExecutableIdle(file), isFalse);
      expect(file.existsSync(), isFalse);
      file.writeAsStringSync('unchanged');
      expect(windowsExecutableIdle(file), isTrue);
      expect(file.readAsStringSync(), 'unchanged');
      expect(windowsExecutableIdle(File(Platform.resolvedExecutable)), isFalse);
    },
    skip: !Platform.isWindows,
  );

  // The Windows workflow supplies the checksum-pinned previous release.
  // No network access or application launch in the regular unit test run.
  final fixture = Platform.environment['CORE_TEST_ODD_BASE'];
  test(
    'Windows Updates installs verified Odd Shift 1.5 to 1.6 in isolation',
    () async {
      final profile = await Directory.systemTemp.createTemp('core-queue-win-');
      addTearDown(() => profile.delete(recursive: true));
      final old = await Directory(
        '${profile.path}/CoreManagedGames/OddShift-1.5.0',
      ).create(recursive: true);
      const exe = 'OddShift-Windows/OddShift.exe';
      await extractGame(
        archive: File(fixture!),
        target: old,
        files: {exe, 'OddShift-Windows/OddShift.pck'},
        size: 44754930,
        digest:
            'sha256:135f611ea94876cf29abe8d6bfb95532dc69979bdea8e67ee5bcdce9e1306fc6',
        cancelled: () => false,
      );
      final save = File('${profile.path}/fixture.save')
        ..writeAsStringSync('keep');
      final live = Library(
        preferences: await SharedPreferences.getInstance(),
        github: GitHub(),
        device: pc,
      )..projects = [app('odd-shift')];
      addTearDown(live.dispose);
      final native = WindowsGames(live, profile: profile);
      final updates = UpdateQueue(
        WindowsUpdates(live, manager: native),
        (title, message, action) async => false,
      );
      addTearDown(updates.dispose);
      await updates.scan(refresh: false);
      final job = updates.rows.single;
      expect(job.item.installed, '1.5.0');
      expect(job.item.version, '1.6.0');
      expect(job.eligible, isTrue, reason: job.item.disabledReason);
      await updates.start();
      expect(
        job.stage,
        UpdateStage.done,
        reason: '${job.message} ${native.status}',
      );
      expect(await native.installed(Item.odd), '1.6.0');
      expect(File('${old.path}/$exe').existsSync(), isTrue);
      expect(save.readAsStringSync(), 'keep');
      await updates.scan(refresh: false);
      expect(updates.rows, isEmpty);
    },
    skip: !Platform.isWindows || fixture == null,
    timeout: const Timeout(Duration(minutes: 4)),
  );
}
