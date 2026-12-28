import 'dart:io';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:originguessr/game.dart';
import 'package:originguessr/journal.dart';
import 'package:originguessr/main.dart' as game;
import 'package:originguessr/material.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'startup signal requires a verified deck and working native journal',
    () async {
      final dir = await Directory.systemTemp.createTemp('origin-probe-');
      const channel = MethodChannel('origin/storage');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      addTearDown(() async {
        messenger.setMockMethodCallHandler(channel, null);
        await dir.delete(recursive: true);
      });
      final geography = await File('assets/atlas.json').readAsString();
      final content = await File('assets/cards.json').readAsString();
      final atlas = Atlas(geography, content);
      final file = File('${dir.path}/journal.v1');
      final store = await Store.load(atlas, file);
      expect(await store.save(const Journal(stamps: {'fr'})), isTrue);
      final before = await file.readAsBytes();
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'verifyDeck');
        return call.arguments[0] == geography && call.arguments[1] == content;
      });
      await game.verifyMacStartup(store, geography, content);
      await expectLater(
        game.verifyMacStartup(store, geography, '[]'),
        throwsStateError,
      );
      await expectLater(
        game.verifyMacStartup(Store(atlas), geography, content),
        throwsStateError,
      );
      expect(await file.readAsBytes(), before);
      expect(dir.listSync().map((f) => f.path), [file.path]);
    },
  );

  testWidgets('Mac launch, ordinary journal, mouse input and resize', (
    t,
  ) async {
    final directory = await t.runAsync(
      () => Directory.systemTemp.createTemp('origin-mac-'),
    );
    const storage = MethodChannel('origin/storage');
    final messenger = t.binding.defaultBinaryMessenger;
    final requests = <String>[];
    messenger.setMockMethodCallHandler(storage, (call) async {
      requests.add(call.method);
      return directory!.path;
    });
    addTearDown(() async {
      messenger.setMockMethodCallHandler(storage, null);
      await directory!.delete(recursive: true);
      t.view.resetPhysicalSize();
      t.view.resetDevicePixelRatio();
    });
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(800, 600);
    await t.runAsync(game.main);
    await t.pumpAndSettle();
    expect(requests, ['folder']);
    expect(find.textContaining('Storage unavailable'), findsNothing);
    final app = t.widget<game.OriginApp>(find.byType(game.OriginApp));
    expect(app.store.file?.path, '${directory!.path}/journal.v1');
    final daily = find.text('Play daily');
    await t.ensureVisible(daily);
    await t.pumpAndSettle();
    await t.tap(daily, kind: PointerDeviceKind.mouse);
    await t.pumpAndSettle();
    expect(find.byTooltip('Close trip'), findsOneWidget);
    for (final size in [const Size(360, 480), const Size(1440, 900)]) {
      t.view.physicalSize = size;
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    }
    await t.tap(find.byTooltip('Close trip'), kind: PointerDeviceKind.mouse);
    await t.pumpAndSettle();
    await t.pumpWidget(const SizedBox.shrink());
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
}
