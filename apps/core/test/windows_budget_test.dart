import 'dart:io';
import 'package:core_app/data/game_catalog.dart';
import 'package:core_app/data/github.dart';
import 'package:core_app/data/library.dart';
import 'package:core_app/data/windows_games.dart';
import 'package:core_app/main.dart';
import 'package:core_app/platform/device.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _Desktop extends Device {
  @override
  bool get windows => true;
  @override
  bool get windowsX64 => true;
  @override
  bool get linux => false;
  @override
  bool get android => false;
  @override
  bool get secureStorage => false;
}

void main() {
  testWidgets(
    'Windows Library shows verified TipStroke without REST, retries an offline check and coalesces catalog reads',
    (t) async {
      final seed = File('assets/windows-v1.json').readAsStringSync();
      final calls = <Uri>[];
      var offline = false;
      final client = MockClient((req) async {
        expect(req.headers.containsKey('authorization'), false);
        calls.add(req.url);
        if (req.url != WindowsCatalog.endpoint) return http.Response('{}', 429);
        if (calls.length == 1) {
          return http.Response(seed, 200, headers: {'etag': '"desktop"'});
        }
        expect(req.headers['if-none-match'], '"desktop"');
        return http.Response('', offline ? 503 : 304);
      });
      SharedPreferences.setMockInitialValues({
        'github.budgetRemaining': 0,
        'github.budgetReset': DateTime.now()
            .add(const Duration(hours: 1))
            .millisecondsSinceEpoch,
      });
      final prefs = await SharedPreferences.getInstance();
      final catalog = WindowsCatalog(prefs, client, seed);
      final lib = Library(
        device: _Desktop(),
        github: GitHub(client: client),
        windowsCatalog: catalog,
        preferences: prefs,
      );
      addTearDown(lib.dispose);
      await t.binding.setSurfaceSize(const Size(1200, 850));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.runAsync(() async {
        await lib.init();
        await catalog.refresh();
      });
      expect(lib.github.budgetExhausted, isTrue);
      expect(lib.github.connected, isFalse);
      await t.pumpWidget(CoreApp(library: lib));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).first, 'TipStroke');
      await t.pumpAndSettle();
      await t.tap(find.text('TipStroke').last);
      await t.pumpAndSettle();
      await t.tap(find.text('Development').last);
      await t.pumpAndSettle();
      expect(find.text('Install for Windows'), findsOneWidget);
      expect(find.textContaining('GitHub requests'), findsNothing);
      expect(find.textContaining('APK'), findsNothing);
      expect(find.text('Download for Windows x64'), findsNothing);
      expect(find.text('Load GitHub activity'), findsOneWidget);
      final tip = lib.projects.singleWhere((p) => p.id == 'tipstroke');
      final games = WindowsGames(lib);
      addTearDown(games.dispose);
      final offer = games.localOffer(tip, true)!;
      expect(offer.assetId, 966622035);
      expect(offer.version, '0.1.4-dev.220729217');
      expect(
        offer.publicDownload.toString(),
        'https://github.com/khonager/TipStroke/releases/download/windows-v0.1.4-dev.220729217/TipStroke-Windows-x64.zip',
      );
      final stable = games.localOffer(tip, false)!;
      expect(stable.assetId, 966435386);
      expect(stable.dev, isFalse);
      expect(stable.version, '0.1.3');
      expect(
        stable.publicDownload.toString(),
        'https://github.com/khonager/TipStroke/releases/download/v0.1.3/TipStroke-Windows-x64.zip',
      );
      final item = WindowsGames.localItem(tip)!;
      expect(games.isUpgrade(item, '0.1.3-dev.220715342', stable), isFalse);
      expect(games.isUpgrade(item, '0.1.4-dev.220729217', stable), isFalse);
      expect(games.isUpgrade(item, '0.1.3', offer), isTrue);
      await t.tap(find.text('Stable').last);
      await t.pumpAndSettle();
      expect(find.textContaining('Windows x64 · 0.1.3 ·'), findsOneWidget);
      expect(find.text('Install for Windows'), findsOneWidget);
      await t.tap(find.text('Development').last);
      await t.pumpAndSettle();
      expect(
        find.textContaining('Windows x64 · 0.1.4-dev.220729217'),
        findsOneWidget,
      );
      expect(calls, [WindowsCatalog.endpoint]);
      final checked = catalog.lastCheck;
      offline = true;
      await t.runAsync(
        () => Future.wait([
          catalog.refresh(force: true),
          catalog.refresh(force: true),
        ]),
      );
      await t.pumpAndSettle();
      expect(catalog.lastCheck, checked);
      expect(calls.length, 2);
      expect(find.text('Retry catalog'), findsOneWidget);
      expect(find.textContaining('Saved Windows releases'), findsOneWidget);
      expect(games.localOffer(tip, true)!.assetId, offer.assetId);
      offline = false;
      await t.runAsync(() async {
        await t.tap(find.text('Retry catalog'));
        await catalog.refresh();
      });
      await t.pumpAndSettle();
      expect(calls.length, 3);
      expect(catalog.stale, isFalse);
      await t.runAsync(lib.refresh);
      await t.pumpAndSettle();
      expect(calls, List.filled(4, WindowsCatalog.endpoint));
      expect(lib.refreshNotice, isNull);
      expect(find.text('Retry catalog'), findsNothing);
    },
  );
}
