import 'dart:convert';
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
    'Linux CoreApp opens bundled Deck library and navigates without touch',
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
      final lib = Library(
        preferences: await SharedPreferences.getInstance(),
        github: GitHub(
          client: MockClient((r) async {
            if (r.url.path != '/repos/khonager/core/releases') {
              return http.Response('', 404);
            }
            expect(r.headers['Authorization'], isNull);
            const tag = 'elemental-0.4.0-dev.1';
            const name = 'Elemental-Crossing-v0.4-Linux.tar.gz';
            const web = 'https://github.com/khonager/core/releases';
            return http.Response(
              jsonEncode([
                {
                  'tag_name': tag,
                  'target_commitish': 'a' * 40,
                  'html_url': '$web/tag/$tag',
                  'prerelease': true,
                  'draft': false,
                  'published_at': '2026-12-27T11:00:00Z',
                  'assets': [
                    {
                      'id': 123,
                      'name': name,
                      'digest': 'sha256:${'c' * 64}',
                      'size': 1024,
                      'state': 'uploaded',
                      'url':
                          'https://api.github.com/repos/khonager/core/releases/assets/123',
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
        await withVirtualController(tester, (button, _) async {
          Future<void> tap(int code) async {
            button(code, 1);
            await tester.pump(const Duration(milliseconds: 25));
            button(code, 0);
            await tester.pumpAndSettle();
          }

          expect(FocusManager.instance.primaryFocus?.debugLabel, 'Game action');
          final title = find.text('ShadowStrikeArena').first;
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
          expect(find.text('Element of Survival'), findsNWidgets(2));
          expect(find.textContaining('Available 0.4.0'), findsOneWidget);
          expect(find.text('Install'), findsOneWidget);
          expect(find.text('Private games'), findsNothing);
          await tap(1);
          await tap(11);
          await tap(11);
          expect(FocusManager.instance.primaryFocus?.debugLabel, 'Game 1');
          await tap(11);
          expect(FocusManager.instance.primaryFocus?.debugLabel, 'Game 0');
        });
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
      }
    },
    skip:
        !Platform.isLinux ||
        Platform.environment['CORE_TEST_TEMP_PROFILE'] != '1',
  );
}
