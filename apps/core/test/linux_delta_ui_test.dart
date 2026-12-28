import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:core_app/data/core_updater.dart';
import 'package:core_app/data/game_catalog.dart';
import 'package:core_app/data/github.dart';
import 'package:core_app/data/library.dart';
import 'package:core_app/domain/project.dart';
import 'package:core_app/platform/device.dart';
import 'package:core_app/platform/linux_store.dart';
import 'package:core_app/ui/linux_home.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Store extends LinuxStore {
  _Store(this.version, Directory root) : super(dataHome: root.path);

  final String version;

  @override
  Future<Map<String, dynamic>?> localEntry(String id) async => id == 'elemental'
      ? {'version': version, 'dev': true, 'digest': 'sha256:${'a' * 64}'}
      : null;

  @override
  Future<bool> running(String id) async => false;
}

class _NoCoreUpdate extends CoreUpdater {
  _NoCoreUpdate(Directory root) : super(cache: root);
  @override
  Future<void> start() async {}
}

// LinuxDownload opens and locks the partial file on a real file descriptor.
Future<void> _waitFor(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 100 && !done(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 10));
  }
  expect(done(), isTrue);
}

void main() {
  if (!LinuxStore.supported) return;
  final linux = TargetPlatformVariant.only(TargetPlatform.linux);
  final seed = File('test/fixtures/games-revision-1.json').readAsStringSync();
  final game =
      (jsonDecode(File('assets/catalog.json').readAsStringSync()) as List)
          .cast<Map<String, dynamic>>()
          .map(Project.fromJson)
          .singleWhere((p) => p.id == 'elemental');

  Future<void> open(
    WidgetTester tester,
    String version,
    MockClientHandler request, {
    Future<http.Response>? history,
  }) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final root = Directory.systemTemp.createTempSync('delta-ui-');
    addTearDown(() => root.deleteSync(recursive: true));
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final client = MockClient((r) async {
      if (r.url == GameCatalog.endpoint) return http.Response(seed, 200);
      if (r.url == GameCatalog.endpoint.resolve('eos-history-v1.json')) {
        if (history != null) return history;
        return http.Response('no history', 404);
      }
      return request(r);
    });
    final library = Library(
      preferences: prefs,
      github: GitHub(client: client),
      device: Device(),
      gameCatalog: GameCatalog(prefs, client, seed),
    )..projects = [game];
    addTearDown(library.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: GameLibrary(
          library: library,
          projects: [game],
          store: _Store(version, root),
          offline: root,
          cache: root,
          updater: _NoCoreUpdate(root),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'Deck shows the small transfer and waits for consent before full download',
    (tester) async {
      final files = <String>[];
      final held = Completer<http.Response>();
      await open(tester, '0.30.0', (r) async {
        files.add(r.url.pathSegments.last);
        if (files.length == 1) return held.future;
        return http.Response('unavailable', 503);
      });

      // 15,382,981 patch bytes plus the manifest, release notes and credits.
      expect(find.textContaining('Small update up to 15.4 MB'), findsOneWidget);
      expect(find.textContaining('326.5 MB'), findsNothing);
      expect(find.text('Play'), findsOneWidget);
      await tester.tap(find.text('Update'));
      await tester.pump();
      await _waitFor(tester, () => files.isNotEmpty);
      expect(find.textContaining('Downloading small update'), findsOneWidget);
      expect(find.textContaining('326.5 MB'), findsNothing);
      expect(find.text('Cancel'), findsOneWidget);
      held.complete(http.Response('offline', 503));

      final retry = find.text('Retry small');
      final full = find.text('Download full · 326.5 MB');
      await _waitFor(tester, () => retry.evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      expect(files, ['Elemental-Crossing-v0.31.delta.json']);
      expect(find.textContaining('Small download interrupted'), findsOneWidget);
      expect(full, findsOneWidget);
      expect(find.text('Play'), findsOneWidget);
      await tester.tap(full);
      await tester.pumpAndSettle();
      expect(find.text('Download full game?'), findsOneWidget);
      // LinuxGamepad maps the controller's B button to Escape.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(files, hasLength(1));

      await tester.tap(retry);
      await tester.pump();
      await _waitFor(
        tester,
        () => files.length > 1 && retry.evaluate().isNotEmpty,
      );
      await tester.pumpAndSettle();
      expect(files, List.filled(2, 'Elemental-Crossing-v0.31.delta.json'));
      await tester.tap(full);
      await tester.pumpAndSettle();
      expect(files, hasLength(2));
      await tester.tap(find.text('Download full'));
      await tester.pump();
      await _waitFor(
        tester,
        () => files.length > 2 && find.text('Play').evaluate().isNotEmpty,
      );
      expect(files.last, 'Elemental-Crossing-v0.31-Linux.tar.gz');
      expect(files, hasLength(3));
      await tester.pumpWidget(const SizedBox.shrink());
    },
    variant: linux,
  );

  testWidgets('Deck explains a full-only update before any transfer', (
    tester,
  ) async {
    final files = <Uri>[];
    final lookup = Completer<http.Response>();
    await open(tester, '0.29.0', (r) async {
      files.add(r.url);
      return http.Response('offline', 503);
    }, history: lookup.future);
    expect(find.text('Checking for a smaller update…'), findsOneWidget);
    expect(find.text('Play'), findsOneWidget);
    expect(find.text('Download full'), findsNothing);
    expect(find.text('Update'), findsNothing);
    lookup.complete(http.Response('no history', 404));
    await _waitFor(
      tester,
      () => find.text('Checking for a smaller update…').evaluate().isEmpty,
    );
    expect(find.textContaining('326.5 MB full download'), findsOneWidget);
    expect(
      find.textContaining('Could not check earlier patches'),
      findsOneWidget,
    );
    expect(find.textContaining('Small update up to'), findsNothing);
    expect(find.text('Retry small'), findsNothing);
    expect(find.text('Play'), findsOneWidget);
    expect(files, isEmpty);
    await tester.tap(find.text('Download full'));
    await tester.pumpAndSettle();
    expect(find.text('Download full game?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(files, isEmpty);
    await tester.tap(find.text('Download full'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Download full'),
      ),
    );
    await tester.pump();
    await _waitFor(
      tester,
      () => files.isNotEmpty && find.text('Play').evaluate().isNotEmpty,
    );
    expect(
      files.single.pathSegments.last,
      'Elemental-Crossing-v0.31-Linux.tar.gz',
    );
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: linux);
}
