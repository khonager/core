import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:core_app/data/game_catalog.dart';
import 'package:core_app/data/github.dart';
import 'package:core_app/data/library.dart';
import 'package:core_app/data/update_queue.dart';
import 'package:core_app/data/windows_games.dart';
import 'package:core_app/data/windows_updates.dart';
import 'package:core_app/domain/project.dart';
import 'package:core_app/platform/catalog_link.dart' show Item;
import 'package:core_app/platform/linux_archive.dart' show extractGame;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/windows_update_fakes.dart';

void main() {
  late Library library;
  late TestWindowsDevice pc;
  late TestWindowsGames games;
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
      device: pc = TestWindowsDevice(),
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
    games = TestWindowsGames(library);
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

  test('Native Windows update suite has real HTTP available', () {
    // testWidgets installs a process-wide fake HttpClient that returns 400.
    // Keep widget registrations in their own suite.
    expect(HttpOverrides.current, isNull);
  });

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

  test(
    'Odd Shift updates only from the chosen channel and never rolls back',
    () async {
      final p = app('odd-shift');
      games.versions[Item.odd] = '1.6.0';
      await queue.scan(refresh: false);
      expect(queue.rows, isEmpty);
      await library.rememberChannel(p, true);
      await queue.scan(refresh: false);
      final job = queue.rows.single;
      expect(job.item.installed, '1.6.0');
      expect(job.item.version, '1.7.0-dev.1');
      expect(job.item.development, isTrue);
      await library.rememberChannel(p, false);
      await queue.start(job);
      expect(job.stage, UpdateStage.failed);
      expect(games.calls, isEmpty);
      games.versions[Item.odd] = '1.7.0-dev.1';
      await queue.scan(refresh: false);
      expect(queue.rows, isEmpty);
      expect(requested, isEmpty);
    },
  );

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
    'Windows Updates installs Odd Shift 1.5 to 1.6 then opt-in Development in isolation',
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
      final stableExe = native.verifiedExecutable!;
      final project = live.projects.single;
      await live.rememberChannel(project, true);
      await updates.scan(refresh: false);
      final development = updates.rows.single;
      expect(development.item.installed, '1.6.0');
      expect(development.item.version, '1.7.0-dev.1');
      expect(
        development.eligible,
        isTrue,
        reason: development.item.disabledReason,
      );
      await updates.start();
      expect(development.stage, UpdateStage.done, reason: native.status);
      expect(await native.installed(Item.odd), '1.7.0-dev.1');
      final image = native.verifiedExecutable!;
      expect(image.path, isNot(stableExe.path));
      expect(native.keepPrevious(Item.odd), isFalse);
      expect(stableExe.parent.parent.existsSync(), isFalse);
      expect(File('${old.path}/$exe').existsSync(), isTrue);
      expect(save.readAsStringSync(), 'keep');
      final readme = File('${image.parent.path}/README.md');
      final text = await readme.readAsBytes();
      await readme.writeAsString('unexpected');
      await expectLater(native.installed(Item.odd), throwsStateError);
      await readme.writeAsBytes(text);
      expect(await native.installed(Item.odd), '1.7.0-dev.1');
      final run = await Process.run(
        native.verifiedExecutable!.path,
        ['--headless', '--fixed-fps', '60', '--quit-after', '300'],
        workingDirectory: image.parent.path,
        environment: {'APPDATA': profile.path, 'LOCALAPPDATA': profile.path},
      );
      expect(run.exitCode, 0, reason: run.stderr.toString());
      expect(save.readAsStringSync(), 'keep');
      await live.rememberChannel(project, false);
      await updates.scan(refresh: false);
      expect(updates.rows, isEmpty);
      expect(await native.installed(Item.odd), '1.7.0-dev.1');
    },
    skip: !Platform.isWindows || fixture == null,
    timeout: const Timeout(Duration(minutes: 4)),
  );
}
