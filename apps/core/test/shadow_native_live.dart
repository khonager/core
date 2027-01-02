import 'dart:convert';
import 'dart:io';
import 'package:core_app/data/game_catalog.dart';
import 'package:core_app/data/github.dart';
import 'package:core_app/data/library.dart';
import 'package:core_app/domain/project.dart';
import 'package:core_app/main.dart';
import 'package:core_app/platform/device.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/testing.dart';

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

void main() {
  final raw = File('assets/shadow-v22.json').readAsStringSync();
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'Deck shows the Linux 0.6.23 install and experimental mode limits',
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
      final seen = <Uri>[];
      final client = MockClient((req) async {
        seen.add(req.url);
        if (req.url == GameCatalog.endpoint.resolve('shadow-v22.json')) {
          return http.Response.bytes(utf8.encode(raw), 200);
        }
        return http.Response('', 429);
      });
      final feed = GameCatalog.shadow(prefs, client, raw);
      final lib = Library(
        preferences: prefs,
        device: _PC(),
        github: GitHub(client: client),
        shadowGames: feed,
      );
      addTearDown(lib.dispose);
      final payload = await rootBundle.loadString('assets/catalog.json');
      lib.projects = (jsonDecode(payload) as List)
          .cast<Map<String, dynamic>>()
          .map(Project.fromJson)
          .where((p) => p.id == 'shadow-strike-arena')
          .map((p) => p.linuxLibraryProject)
          .toList();
      for (final p in lib.projects) {
        lib.states[p.id] = ProjectState();
        await lib.rememberChannel(p, true);
      }
      await tester.pumpWidget(CoreApp(library: lib));
      for (var i = 0; i < 70; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
        await tester.pump(const Duration(milliseconds: 60));
        if (find.text('ShadowStrikeArena').evaluate().isNotEmpty) break;
      }
      await tester.pumpAndSettle();
      await tester.tap(find.text('Games'));
      await tester.pumpAndSettle();
      expect(find.text('ShadowStrikeArena'), findsWidgets);

      await tester.tap(find.text('ShadowStrikeArena').first);
      await tester.pumpAndSettle();
      expect(find.text('Install'), findsOneWidget);
      expect(find.textContaining('0.6.23'), findsWidgets);
      expect(find.textContaining('Cheetah (Experimental)'), findsOneWidget);
      expect(find.textContaining('Blade 5/5/5'), findsOneWidget);
      expect(find.text('Connect GitHub'), findsNothing);
      expect(seen.any((u) => u.host == 'api.github.com'), false);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );
}
