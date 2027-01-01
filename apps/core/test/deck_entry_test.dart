import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'dart:io';

import 'package:core_app/data/github.dart';
import 'package:core_app/data/library.dart';
import 'package:core_app/domain/project.dart';
import 'package:core_app/main.dart';
import 'package:core_app/platform/device.dart';
import 'package:core_app/ui/linux_home.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'virtual_controller.dart';

class _Deck extends Device {
  @override
  bool get linux => true;
}

void main() {
  testWidgets(
    'Deck library handles finger taps, drags, mouse wheels and controller input',
    (tester) async {
      // Never let a test read a developer's installed games.
      final data = Platform.environment['XDG_DATA_HOME'];
      expect(data, isNotNull);
      expect(data, endsWith('/core-gamepad-data'));
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});
      var minor = 15, queries = 0;
      bool offline = false;
      final lib = Library(
        preferences: await SharedPreferences.getInstance(),
        github: GitHub(
          client: MockClient((r) async {
            expect(r.headers['Authorization'], isNull);
            final tag = 'elemental-0.$minor.0-dev.1';
            final name = 'Elemental-Crossing-v0.$minor-Linux.tar.gz';
            const web = 'https://github.com/khonager/core/releases';
            const sha = 'a5db0a08a878ef1932cdfa4b6ec3c756893c3b23';
            const digest =
                'sha256:ed510c1a5bf1062262fbe7fdfe1514fd2c4b65e98558a93469334a6b9d438f94';
            const repo = '/repos/khonager/core';
            final path = 'distribution/elemental-0.$minor.0.json';
            if (r.url.path == '$repo/git/ref/tags/$tag') {
              return http.Response(
                jsonEncode({
                  'ref': 'refs/tags/$tag',
                  'object': {'type': 'commit', 'sha': sha},
                }),
                200,
              );
            }
            if (r.url.path == '$repo/contents/$path') {
              expect(r.url.queryParameters, {'ref': sha});
              final data = utf8.encode(
                jsonEncode({
                  'name': 'Element of Survival',
                  'version': '0.$minor.0',
                  'channel': 'Development',
                  'platform': 'Linux x86_64',
                  'asset': name,
                  'size': 308386229,
                  'digest': digest,
                }),
              );
              return http.Response(
                jsonEncode({
                  'type': 'file',
                  'path': path,
                  'encoding': 'base64',
                  'content': base64Encode(data),
                  'size': data.length,
                }),
                200,
              );
            }
            if (r.url.path != '$repo/releases') return http.Response('', 404);
            queries++;
            if (offline) return http.Response('', 503);
            return http.Response(
              jsonEncode([
                {
                  'tag_name': tag,
                  'target_commitish': 'distribution/elemental-0.$minor.0',
                  'html_url': '$web/tag/$tag',
                  'prerelease': true,
                  'draft': false,
                  'published_at': '2026-12-27T11:00:00Z',
                  'assets': [
                    {
                      'id': 952950257,
                      'name': name,
                      'digest': digest,
                      'size': 308386229,
                      'state': 'uploaded',
                      'url':
                          'https://api.github.com/repos/khonager/core/releases/assets/952950257',
                      'browser_download_url': '$web/download/$tag/$name',
                    },
                  ],
                },
              ]),
              200,
            );
          }),
        ),
        device: _Deck(),
      );
      addTearDown(lib.dispose);
      final catalog =
          jsonDecode(await rootBundle.loadString('assets/catalog.json'))
              as List;
      lib.projects = catalog
          .cast<Map<String, dynamic>>()
          .map(Project.fromJson)
          .toList();
      for (final project in lib.projects) {
        lib.states[project.id] = ProjectState();
      }
      await tester.pumpWidget(CoreApp(library: lib));
      expect(find.byType(GameLibrary), findsOneWidget);
      try {
        for (var i = 0; i < 100; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump(const Duration(milliseconds: 50));
          if (find.text('Checking installed files…').evaluate().isEmpty) break;
        }
        await tester.pumpAndSettle();
        expect(find.text('Supported on this device'), findsOneWidget);
        await tester.tap(find.text('Websites'));
        await tester.pumpAndSettle();
        expect(find.text('Trans · Website'), findsOneWidget);
        expect(find.text('ShadowStrikeArena'), findsNothing);
        await tester.tap(find.text('Games'));
        await tester.pumpAndSettle();
        expect(find.text('Trans · Website'), findsNothing);
        await tester.tap(find.text('All'));
        await tester.pumpAndSettle();
        await withVirtualController(tester, (button, _) async {
          Future<void> tap(int code) async {
            button(code, 1);
            await tester.pump(const Duration(milliseconds: 25));
            button(code, 0);
            await tester.pumpAndSettle();
          }

          expect(FocusManager.instance.primaryFocus?.debugLabel, 'Game action');
          expect(find.text('Riverfold · Three Currents'), findsNothing);
          for (var i = 0; i < 25; i++) {
            final node = FocusManager.instance.primaryFocus?.context;
            if (node != null &&
                find
                    .ancestor(
                      of: find.byWidget(node.widget),
                      matching: find.byType(SwitchListTile),
                    )
                    .evaluate()
                    .isNotEmpty) {
              break;
            }
            await tap(10); // Right shoulder
          }
          await tap(0); // A toggles device support while retaining All.
          expect(find.text('Riverfold · Three Currents'), findsOneWidget);
          final title = find.text('ShadowStrikeArena').first;
          final side = Scrollable.of(tester.element(title)).position;
          final start = side.pixels;
          await tester.drag(
            title,
            const Offset(0, -85),
            kind: PointerDeviceKind.touch,
          );
          await tester.pumpAndSettle();
          expect(side.pixels, greaterThan(start));
          expect(find.text('ShadowStrikeArena'), findsOneWidget);
          side.jumpTo(0);
          await tester.pumpAndSettle();
          final touch = await tester.createGesture(
            kind: PointerDeviceKind.touch,
          );
          await touch.down(tester.getCenter(title));
          await touch.up();
          await tester.pumpAndSettle();
          expect(find.text('ShadowStrikeArena'), findsNWidgets(2));
          for (final buttons in [kSecondaryMouseButton, kPrimaryMouseButton]) {
            final drag = await tester.createGesture(
              kind: PointerDeviceKind.mouse,
              buttons: buttons,
            );
            await drag.down(tester.getCenter(title));
            await drag.moveBy(const Offset(0, -40));
            await drag.moveBy(const Offset(0, -50));
            await drag.up();
            await drag.removePointer();
            await tester.pumpAndSettle();
            expect(
              side.pixels,
              buttons == kPrimaryMouseButton ? greaterThan(0) : equals(0),
            );
            side.jumpTo(0);
            await tester.pumpAndSettle();
          }
          final mouse = await tester.createGesture(
            kind: PointerDeviceKind.mouse,
          );
          await mouse.addPointer();
          await mouse.moveTo(tester.getCenter(title));
          await tester.pumpAndSettle();
          final pane = Scrollable.of(tester.element(title)).position;
          final before = pane.pixels;
          await tester.sendEventToBinding(
            PointerScrollEvent(
              position: tester.getCenter(title),
              scrollDelta: const Offset(0, 48),
            ),
          );
          await tester.pumpAndSettle();
          expect(pane.pixels, greaterThan(before));
          await mouse.moveTo(tester.getCenter(title));
          await mouse.down(tester.getCenter(title));
          await mouse.up();
          await tester.pumpAndSettle();
          expect(find.text('ShadowStrikeArena'), findsNWidgets(2));
          expect(find.text('Private games'), findsNothing);
          await mouse.removePointer();
          await tap(13);
          expect(FocusManager.instance.primaryFocus?.debugLabel, 'Game 1');
          await tap(11);
          expect(FocusManager.instance.primaryFocus?.debugLabel, 'Game 0');
          await tap(12);
          expect(FocusManager.instance.primaryFocus?.debugLabel, 'Game 1');
          await tap(0);
          expect(FocusManager.instance.primaryFocus?.debugLabel, 'Game action');
          await tap(0);
          expect(find.text('Private games'), findsNothing);
          await tap(1);
          await tap(12);
          expect(FocusManager.instance.primaryFocus?.debugLabel, 'Game 2');
          await tap(0);
          await tap(0); // Development preview or GitHub access.
          if (find.text('View development build').evaluate().isEmpty &&
              find.text('Private games').evaluate().isEmpty) {
            await tap(0);
          }
          expect(find.text('Private games'), findsOneWidget);
          await tap(1);
          expect(find.text('Private games'), findsNothing);
          await tap(1);
          await tap(12);
          expect(FocusManager.instance.primaryFocus?.debugLabel, 'Game 3');
          await tap(0);
          expect(find.text('Elements of Survival'), findsNWidgets(2));
          expect(find.textContaining('Available 0.15.0'), findsOneWidget);
          expect(find.text('Install'), findsOneWidget);
          expect(find.text('Private games'), findsNothing);
          final refresh = find.text('Refresh');
          await tester.ensureVisible(refresh);
          Focus.of(tester.element(refresh)).requestFocus();
          await tester.pumpAndSettle();
          Future<void> settleCheck() async {
            for (var i = 0; i < 100; i++) {
              await tester.runAsync(
                () => Future<void>.delayed(const Duration(milliseconds: 20)),
              );
              await tester.pump(const Duration(milliseconds: 50));
              if (find.text('Checking…').evaluate().isEmpty) break;
            }
            await tester.pumpAndSettle();
            expect(Focus.of(tester.element(refresh)).hasFocus, isTrue);
          }

          minor = 16;
          final queryBase = queries;
          await tap(0);
          await settleCheck();
          expect(queries, queryBase + 1);
          expect(find.textContaining('Available 0.16.0'), findsOneWidget);
          // SDL/Steam Input suppresses a second source for 90 ms on a real stopwatch.
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 150)),
          );
          await tester.pump(const Duration(milliseconds: 200));
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          await settleCheck();
          expect(queries, queryBase + 2);
          offline = true;
          await tester.tap(refresh);
          await settleCheck();
          expect(find.textContaining('Available 0.16.0'), findsOneWidget);
          offline = false;
          minor = 17;
          await tester.tap(refresh);
          await settleCheck();
          expect(find.textContaining('Available 0.17.0'), findsOneWidget);
          await tester.pump(const Duration(milliseconds: 200));
          await tap(1);
          await tap(1);
          await tap(11);
          await tap(11);
          expect(FocusManager.instance.primaryFocus?.debugLabel, 'Game 1');
          await tap(11);
          expect(FocusManager.instance.primaryFocus?.debugLabel, 'Game 0');

          final exitButton = find.text('Exit Core');
          await tester.ensureVisible(exitButton);
          Focus.of(tester.element(exitButton)).requestFocus();
          await tester.pumpAndSettle();
          button(0, 1);
          await tester.pump(const Duration(milliseconds: 30));
          await tester.pump(const Duration(milliseconds: 800));
          expect(find.text('Exit Core?'), findsOneWidget);
          expect(Focus.of(tester.element(find.text('Exit'))).hasFocus, isTrue);
          button(0, 0);
          await tester.pumpAndSettle();
          expect(find.text('Exit Core?'), findsOneWidget);
          await tap(1);
          expect(find.text('Exit Core?'), findsNothing);
          await tester.pump(const Duration(milliseconds: 150));
          await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
          await tester.pumpAndSettle();
          await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
          await tester.pumpAndSettle();
          expect(find.text('Exit Core?'), findsOneWidget);
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
          expect(find.text('Exit Core?'), findsNothing);

          // Stage only the UI state, never write a real update or exit the test host.
          final dynamic deck = tester.state(find.byType(GameLibrary));
          final review =
              deck.confirm('Remove data?', 'Test only', 'Remove')
                  as Future<bool>;
          await tester.pumpAndSettle();
          expect(
            Focus.of(tester.element(find.text('Cancel'))).hasFocus,
            isTrue,
          );
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
          expect(await review, isFalse);
          deck.core.current = '0.1.0-dev.76';
          deck.core.pending = true;
          await tester.tap(find.text('Apps'));
          await tester.pumpAndSettle();
          final coreButton = find.widgetWithText(FilledButton, 'Core');
          await tester.ensureVisible(coreButton);
          await tester.tap(coreButton);
          await tester.pumpAndSettle();
          await tester.tap(find.text('Close to update'));
          await tester.pumpAndSettle();
          expect(find.text('Close Core?'), findsOneWidget);
          expect(Focus.of(tester.element(find.text('Close'))).hasFocus, isTrue);
          await tester.tap(find.text('Cancel'));
          await tester.pumpAndSettle();
          expect(find.text('Close Core?'), findsNothing);
          await tester.pageBack();
          await tester.pumpAndSettle();
          deck.core.pending = false;
          await tester.tap(find.text('All'));
          await tester.pumpAndSettle();
        });
        await tester.ensureVisible(find.text('Devices'));
        await tester.tap(find.text('Devices'));
        await tester.pumpAndSettle();
        expect(find.text('Receive on this Deck'), findsOneWidget);
        expect(find.text('Receive one request'), findsNothing);
        await tester.tap(find.text('Pair phone, tablet or Deck'));
        await tester.pumpAndSettle();
        expect(find.text('LAN off'), findsOneWidget);
        expect(find.text('Receive once'), findsNothing);
        await tester.pageBack();
        await tester.pumpAndSettle();
        FlutterSecureStorage.setMockInitialValues({
          'core.deck.identity.v1': 'unavailable',
        });
        await tester.tap(find.text('Receive on this Deck'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Saved Deck identity unavailable'),
          findsOneWidget,
        );
        expect(find.text('Receive one request'), findsNothing);
        await tester.tap(find.text('Use temporary pairing'));
        await tester.pumpAndSettle();
        expect(find.text('LAN off'), findsOneWidget);
        expect(find.text('Enable for 10 minutes'), findsOneWidget);
        expect(
          await const FlutterSecureStorage().read(key: 'core.deck.identity.v1'),
          'unavailable',
        );
        expect(
          await const FlutterSecureStorage().read(key: 'core.peer.in.v1'),
          isNull,
        );
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
      }
    },
    skip:
        !Platform.isLinux ||
        Platform.environment['CORE_TEST_TEMP_PROFILE'] != '1',
  );
}
