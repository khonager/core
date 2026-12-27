import 'dart:convert';
import 'dart:io';
import 'package:core_app/data/library.dart';
import 'package:core_app/data/github.dart';
import 'package:core_app/domain/project.dart';
import 'package:core_app/platform/device.dart';
import 'package:core_app/ui/desktop_filter.dart';
import 'package:core_app/ui/library_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Host extends Device {
  _Host({this.windows = true, this.windowsX64 = true});
  @override
  final bool windows;
  @override
  final bool windowsX64;
  @override
  bool get linux => false;
  @override
  bool get android => false;
}

void main() {
  final all =
      (jsonDecode(File('assets/catalog.json').readAsStringSync()) as List)
          .cast<Map<String, dynamic>>()
          .map(Project.fromJson)
          .toList();
  Project project(String id) => all.singleWhere((p) => p.id == id);
  test(
    'Unknown host includes all, unsupported Windows architecture offers no managed titles',
    () {
      final filter = DesktopFilter();
      final other = _Host(windows: false, windowsX64: false);
      expect(all.every((p) => filter.accepts(p, other)), true);
      expect(
        filter.accepts(project('tipstroke'), _Host(windowsX64: false)),
        false,
      );
      expect(filter.accepts(project('tipstroke'), _Host()), true);
      expect(filter.accepts(project('trace'), _Host()), false);
      expect(filter.accepts(project('elemental'), _Host()), true);
    },
  );
  testWidgets(
    'Windows switches supported games, apps, websites and all from the library',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(1280, 800);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});
      final lib = Library(
        preferences: await SharedPreferences.getInstance(),
        device: _Host(),
        github: GitHub(client: MockClient((_) async => http.Response('', 503))),
      );
      addTearDown(lib.dispose);
      lib.projects = [
        'tipstroke',
        'trace',
        'elemental',
        'website',
      ].map(project).toList();
      for (final p in lib.projects) {
        lib.states[p.id] = ProjectState();
      }
      await t.pumpWidget(MaterialApp(home: LibraryScreen(library: lib)));
      Future<void> press(String label) async {
        await t.tap(find.text(label).first);
        await t.pumpAndSettle();
      }

      expect(find.text('TipStroke'), findsOneWidget);
      expect(find.text('Trace'), findsNothing);
      await press('Games');
      expect(find.text('Element of Survival'), findsOneWidget);
      expect(find.text('TipStroke'), findsNothing);
      await press('Apps');
      expect(find.text('TipStroke'), findsOneWidget);
      await press('Supported on this device');
      expect(find.text('Trace'), findsOneWidget);
      await press('Websites');
      expect(find.text(project('website').name), findsOneWidget);
      expect(find.text('Trace'), findsNothing);
      await press('All');
      expect(find.text('Trace'), findsOneWidget);
      expect(find.text('Install APK'), findsNothing);
    },
  );
}
