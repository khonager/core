import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:core_app/data/github.dart';
import 'package:core_app/data/library.dart';
import 'package:core_app/data/linux_game.dart';
import 'package:core_app/domain/project.dart';
import 'package:core_app/platform/device.dart';
import 'package:core_app/platform/linux_store.dart';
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

class _Installed extends LinuxStore {
  _Installed({this.exited});
  final Completer<int>? exited;

  @override
  Future<Map<String, dynamic>?> installed(String id) async => {
    'version': '1.0.0',
    'dev': false,
    'digest': 'sha256:${'0' * 64}',
  };
  @override
  Future<bool> running(String id) async => false;
  int plays = 0;
  @override
  Future<int> launch(String id, String executable) async {
    plays++;
    if (exited != null) return exited!.future;
    return 0;
  }
}

void main() {
  if (!LinuxStore.supported) return;
  var version = '1.0.0';
  var offline = false;
  var corrupt = false;
  var body = <int>[1];
  Future<Library> library() async {
    SharedPreferences.setMockInitialValues({});
    final github = GitHub(
      client: MockClient((r) async {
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
      corrupt = true;
      await game.install();
      expect(game.problem, isNotNull);
      expect(game.installed?['version'], '1.0.0');
      corrupt = false;
      await game.install();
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
        await withVirtualController(tester, (button, _) async {
          Future<void> tap(int index) async {
            button(index, 1);
            await tester.pump(const Duration(milliseconds: 25));
            button(index, 0);
            await tester.pump(const Duration(milliseconds: 25));
          }

          expectFocus('Play');
          await tap(0); // A
          expect(store.plays, 1);
          expect(find.text('Play'), findsNothing);
          expect(find.text('Update'), findsNothing);
          await tap(0); // Core must ignore input while the game owns the pad.
          expect(store.plays, 1);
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
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
      }
    },
  );
}
