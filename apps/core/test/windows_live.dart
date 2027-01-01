import 'package:core_app/domain/game_feed.dart';
import 'package:core_app/data/game_catalog.dart';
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
  bool get windowsX64 => true;
  @override
  bool get android => false;
  @override
  bool get linux => false;
}

void main() {
  test(
    'Local Windows cards install public apps without pairing or a token',
    () async {
      final profile = await Directory.systemTemp.createTemp('core-windows-');
      addTearDown(() async {
        // Windows may briefly retain a sharing lock after the native run.
        for (var attempt = 0; ; attempt++) {
          try {
            await profile.delete(recursive: true);
            return;
          } on FileSystemException catch (error) {
            if (error.osError?.errorCode != 32 || attempt >= 10) rethrow;
            await Future<void>.delayed(const Duration(milliseconds: 500));
          }
        }
      });
      SharedPreferences.setMockInitialValues({});
      final client = IOClient();
      final catalog = GameCatalog(
        await SharedPreferences.getInstance(),
        client,
        File('test/fixtures/games-revision-10.json').readAsStringSync(),
      );
      final lib = Library(
        gameCatalog: catalog,
        extraGames: GameCatalog.extra(
          await SharedPreferences.getInstance(),
          client,
          File('assets/extra-v1.json').readAsStringSync(),
        ),
        windowsCatalog: WindowsCatalog(
          await SharedPreferences.getInstance(),
          client,
          File('assets/windows-v1.json').readAsStringSync(),
        ),
        preferences: await SharedPreferences.getInstance(),
        github: GitHub(client: client),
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

      for (final pair in [
        (Item.tipstroke, 'tipstroke'),
        (Item.unai, 'unai'),
        (Item.majika, 'majika'),
        (Item.typesync, 'typesync'),
        (Item.trans, 'trans'),
        (Item.glowferry, 'glowferry'),
        (Item.pocket, 'pocket-parade'),
        (Item.elemental, 'elemental'),
      ]) {
        final project = lib.projects.singleWhere((p) => p.id == pair.$2);
        expect(WindowsGames.offer(project, false), isNull);
        await lib.rememberChannel(project, true);
        final build = games.localOffer(project, true)!;
        expect(await games.installed(pair.$1), isNull);
        final saveMarker = File('${profile.path}/document.tip')
          ..writeAsStringSync('keep');
        final oldDir = Directory(
          '${profile.path}/CoreManagedGames/TipStroke-0.1.2-preview.1',
        );
        if (pair.$1 == Item.tipstroke) {
          expect(build.version, '0.1.4-dev.220729217');
          final old = await client.get(
            Uri.parse(
              'https://github.com/khonager/TipStroke/releases/download/windows-v0.1.2-preview.1/TipStroke-Windows-x64.zip',
            ),
          );
          expect(old.statusCode, 200);
          final zip = File('${profile.path}/old.zip')
            ..writeAsBytesSync(old.bodyBytes);
          await extractGame(
            archive: zip,
            target: await oldDir.create(recursive: true),
            files: WindowsGames.tipPaths('0.1.2-preview.1'),
            size: 15139078,
            digest:
                'sha256:862f8367e8d7803fe54fe3df825b53acbf7cbe89b3290899b1865149d2d19d53',
            cancelled: () => false,
          );
          expect(await games.installed(pair.$1), '0.1.2-preview.1');
        }
        await games.installLocal(project);
        expect(saveMarker.readAsStringSync(), 'keep');
        if (pair.$1 == Item.tipstroke) {
          expect(File('${oldDir.path}/tipstroke.exe').existsSync(), isTrue);
        }
        expect(
          await games.installed(pair.$1),
          build.version,
          reason: games.status,
        );
        await expectLater(games.installLocal(project), throwsStateError);
        if (pair.$1 == Item.elemental) {
          catalog.current = GameFeed.parse(
            File('assets/games-v1.json').readAsStringSync(),
            previous: catalog.current,
          );
          expect(games.localOffer(project, true)!.version, '0.38.0');
          expect(await games.installed(pair.$1), '0.37.0');
          final save = File('${profile.path}/fixture.save')
            ..writeAsStringSync('keep');
          await games.installLocal(project);
          expect(
            await games.installed(pair.$1),
            '0.38.0',
            reason: games.status,
          );
          expect(save.readAsStringSync(), 'keep');
          await expectLater(games.installLocal(project), throwsStateError);
        }
        if (Platform.isWindows &&
            const {
              Item.elemental,
              Item.glowferry,
              Item.pocket,
            }.contains(pair.$1)) {
          final base = '${profile.path}/CoreManagedGames';
          final (dir, name) = switch (pair.$1) {
            Item.pocket => (
              '$base/PocketParade-0.1.0/PocketParade-Windows',
              'PocketParade',
            ),
            Item.glowferry => (
              '$base/Glowferry-0.1.1/Glowferry-Windows',
              'Glowferry',
            ),
            _ => (
              '$base/elemental-0.38.0/Elemental-Crossing-v0.38-Windows',
              'elemental',
            ),
          };
          final run = await Process.run(
            '$dir/$name.exe',
            ['--headless', '--fixed-fps', '60', '--quit-after', '300'],
            workingDirectory: dir,
            environment: {
              'APPDATA': profile.path,
              'LOCALAPPDATA': profile.path,
            },
          );
          expect(run.exitCode, 0, reason: run.stderr.toString());
        }
      }
    },
    timeout: const Timeout(Duration(minutes: 13)),
  );

  test(
    'Public Windows installs, cancellation, approved update and local validation',
    () async {
      final profile = await Directory.systemTemp.createTemp('core-windows-');
      addTearDown(() => profile.delete(recursive: true));
      SharedPreferences.setMockInitialValues({});
      final client = IOClient();
      final lib = Library(
        preferences: await SharedPreferences.getInstance(),
        github: GitHub(client: client),
        gameCatalog: GameCatalog(
          await SharedPreferences.getInstance(),
          client,
          File('assets/games-v1.json').readAsStringSync(),
        ),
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
      expect(lib.prefersDevelopment(shadow), isTrue);
      await lib.rememberChannel(shadow, false);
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
        if (Platform.isWindows) {
          final dest = await Directory.systemTemp.createTemp('core-odd-move-');
          addTearDown(() => dest.delete(recursive: true));
          final save = File('${profile.path}/existing.save')
            ..writeAsStringSync('keep');
          expect(await games.installed(Item.odd), '1.5.0');
          await games.moveInstallation(Item.odd, dest.path, '1.5.0');
          expect(await games.installed(Item.odd), '1.5.0');
          final moved = Directory(games.location(Item.odd, '1.5.0'));
          expect(
            FileSystemEntity.identicalSync(
              moved.parent.parent.path,
              '${dest.path}/CoreManagedGames',
            ),
            isTrue,
          );
          // This fixture was manually extracted, before ownership receipts.
          // Moving it may copy the verified tree but must keep the original.
          final original = File(
            '${previous.path}/OddShift-Windows/OddShift.exe',
          );
          final copy = File('${moved.path}/OddShift-Windows/OddShift.exe');
          expect(original.existsSync(), isTrue);
          expect(
            FileSystemEntity.identicalSync(original.path, copy.path),
            isFalse,
          );
          expect(original.lengthSync(), copy.lengthSync());
          await expectLater(
            games.uninstallManaged(Item.odd, '1.5.0'),
            throwsA(isA<WindowsMoveFailure>()),
          );
          expect(original.existsSync() && copy.existsSync(), isTrue);
          expect(save.readAsStringSync(), 'keep');
        }
      } else {
        await previous.delete();
      }
      final oldFight = Platform.environment['CORE_TEST_FIGHT_BASE'];
      if (oldFight != null) {
        final folder = await Directory(
          '$path/ShadowStrikeArena-0.5.1',
        ).create(recursive: true);
        await extractGame(
          archive: File(oldFight),
          target: folder,
          files: {
            'ShadowStrikeArena-Windows/ShadowStrikeArena.exe',
            'ShadowStrikeArena-Windows/ShadowStrikeArena.pck',
          },
          size: 43608109,
          digest:
              'sha256:0bb7b03fed2c16a5378e7d8e493d207d121a553558a94fffed320825d41495ee',
          cancelled: () => false,
        );
        expect(await games.installed(Item.shadow), '0.5.1');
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
          expect(sender.pending?.offer.item, item);
          sender.dismissPending();
        }
        expect(await request(op), Receipt.queued);
        while (games.busy) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
        final v = item == Item.odd ? '1.6.0' : '0.6.10';
        expect(await games.installed(item), v, reason: games.status);
        expect(sender.pending?.offer.item, item);
        final statusPort = Completer<int>();
        final statusServer = Link(
          receiver,
          loopback: true,
        ).receive(ip, target, statusPort.complete);
        expect(
          await Link(
            sender,
            loopback: true,
          ).checkPending(ip, await statusPort.future),
          v,
        );
        await statusServer;
        expect(sender.pending, isNull);
        final title = windowsTitles[item]!;
        final dir = '${games.location(item, v)}/$title-Windows';
        if (Platform.isWindows && item == Item.odd && source != null) {
          expect(
            FileSystemEntity.identicalSync(
              Directory(games.location(item, v)).parent.path,
              Directory(games.location(item, '1.5.0')).parent.path,
            ),
            isTrue,
          );
          expect(
            File('${profile.path}/existing.save').readAsStringSync(),
            'keep',
          );
        }
        if (item == Item.shadow) {
          expect(File('$dir/APPLE.md').existsSync(), isFalse);
          expect(File('$dir/ANDROID.md').existsSync(), isFalse);
          final injected = File('$dir/ANDROID.md');
          await injected.writeAsString('unexpected');
          await expectLater(target.inspect(item), throwsStateError);
          await injected.delete();
        }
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
          File(
            '${games.location(Item.odd, "1.5.0")}/OddShift-Windows/OddShift.exe',
          ).existsSync(),
          true,
        );
      }
    },
    timeout: const Timeout(Duration(minutes: 8)),
  );
}
