import 'dart:async';
import 'dart:convert';
import 'dart:io' hide Link;
import 'package:core_app/data/github.dart';
import 'package:core_app/data/library.dart';
import 'package:core_app/data/windows_games.dart';
import 'package:core_app/domain/project.dart';
import 'package:core_app/platform/catalog_link.dart';
import 'package:core_app/platform/device.dart';
import 'package:core_app/platform/linux_archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/io_client.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _PC extends Device {
  @override
  bool get windows => true;
  @override
  bool get linux => false;
}

void main() {
  test(
    'Public Windows installs, cancellation, approved update and local validation',
    () async {
      final profile = await Directory.systemTemp.createTemp('core-windows-');
      addTearDown(() => profile.delete(recursive: true));
      SharedPreferences.setMockInitialValues({});
      final lib = Library(
        preferences: await SharedPreferences.getInstance(),
        github: GitHub(client: IOClient()),
        device: _PC(),
      );
      addTearDown(lib.dispose);
      lib.projects =
          (jsonDecode(File('assets/catalog.json').readAsStringSync()) as List)
              .cast<Map<String, dynamic>>()
              .map(Project.fromJson)
              .map((p) => p.windowsReleaseProject)
              .toList();
      final games = WindowsGames(lib, profile: profile);
      addTearDown(games.dispose);
      final odd = lib.projects.singleWhere((p) => p.id == 'odd-shift');
      final shadow = lib.projects.singleWhere(
        (p) => p.id == 'shadow-strike-arena',
      );
      bool allow = false;
      Future<bool> consent(String who, Permission p, Item i, String? v) async =>
          allow;
      await expectLater(games.target(Item.shadow, consent), throwsStateError);
      await expectLater(games.target(Item.currents, consent), throwsStateError);
      await lib.rememberChannel(shadow, true);
      final path = '${profile.path}/CoreManagedGames';
      final previous = await Directory(
        '$path/OddShift-1.5.0',
      ).create(recursive: true);
      final source = Platform.environment['CORE_TEST_ODD_BASE'];
      if (source != null) {
        await extractGame(
          archive: File(source),
          target: previous,
          files: {
            'OddShift-Windows/OddShift.exe',
            'OddShift-Windows/OddShift.pck',
          },
          size: 44754930,
          digest:
              'sha256:135f611ea94876cf29abe8d6bfb95532dc69979bdea8e67ee5bcdce9e1306fc6',
          cancelled: () => false,
        );
      } else {
        await previous.delete();
      }
      final oldFight = Platform.environment['CORE_TEST_FIGHT_BASE'];
      if (oldFight != null) {
        final folder = await Directory(
          '$path/ShadowStrikeArena-0.5.0',
        ).create(recursive: true);
        await extractGame(
          archive: File(oldFight),
          target: folder,
          files: {
            'ShadowStrikeArena-Windows/ShadowStrikeArena.exe',
            'ShadowStrikeArena-Windows/ShadowStrikeArena.pck',
          },
          size: 43574983,
          digest:
              'sha256:25fcbe83617de65208e51be768e6505b48795c975a323cc2457973605e43794e',
          cancelled: () => false,
        );
        expect(await games.installed(Item.shadow), '0.5.0');
      }
      final a = await DeviceKeys.ephemeral(), b = await DeviceKeys.ephemeral();
      Future<Pairing> pair(DeviceKeys k, String code) async {
        final map = <String, String?>{};
        final p = Pairing(k, code, (key) async => map[key], (key, v) async {
          map[key] = v;
        });
        await p.enable(Permission.values.toSet(), (x, y, z) async => true);
        return p;
      }

      final receiver = await pair(a, b.code), sender = await pair(b, a.code);
      final ip = InternetAddress.loopbackIPv4;
      for (final item in [Item.odd, Item.shadow]) {
        final target = await games.target(item, consent);
        final op = (item == Item.odd ? source : oldFight) != null
            ? Permission.update
            : Permission.install;
        Future<Receipt> request(Permission action) async {
          final port = Completer<int>();
          final waiting = Link(
            receiver,
            loopback: true,
          ).receive(ip, target, port.complete);
          final reply = await Link(sender, loopback: true).request(
            ip,
            await port.future,
            (sys, dev, menu) async {
              expect(sys, System.windows);
              expect(dev, item == Item.shadow);
              return menu.singleWhere(
                (o) => o.item == item && o.action == action,
              );
            },
          );
          await waiting;
          return reply;
        }

        allow = false;
        expect(await request(op), Receipt.declined);
        expect(games.busy, false);
        allow = true;
        final snapshot = await target.inspect(item);
        await expectLater(
          target.execute(op, item, snapshot, () async => false),
          throwsStateError,
        );
        if (item == Item.odd) {
          await lib.rememberChannel(odd, true);
          await expectLater(target.inspect(item), throwsStateError);
          await lib.rememberChannel(odd, false);
          expect(await request(op), Receipt.queued);
          games.cancel();
          while (games.busy) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
          }
          expect(await games.installed(item), source == null ? null : '1.5.0');
        }
        expect(await request(op), Receipt.queued);
        while (games.busy) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
        final v = item == Item.odd ? '1.6.0' : '0.5.1';
        expect(await games.installed(item), v, reason: games.status);
        final title = windowsTitles[item]!;
        final dir = '$path/$title-$v/$title-Windows';
        if (Platform.isWindows) {
          final run = await Process.run(
            '$dir/$title.exe',
            ['--headless', '--fixed-fps', '60', '--quit-after', '300'],
            workingDirectory: dir,
            environment: {
              'APPDATA': profile.path,
              'LOCALAPPDATA': profile.path,
            },
          );
          expect(run.exitCode, 0, reason: run.stderr.toString());
        }
        expect((await target.inspect(item)).launchable, true);
        final unexpected = File('$dir/unexpected.dll');
        await unexpected.writeAsString('fixture');
        await expectLater(target.inspect(item), throwsStateError);
        await unexpected.delete();
        await File('$dir/$title.pck').writeAsString('modified');
        await expectLater(target.inspect(item), throwsStateError);
      }
      if (source != null) {
        expect(
          File('${previous.path}/OddShift-Windows/OddShift.exe').existsSync(),
          true,
        );
      }
    },
    timeout: const Timeout(Duration(minutes: 8)),
  );
}
