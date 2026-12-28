import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:originguessr/material.dart';
import 'package:originguessr/game.dart';
import 'package:originguessr/journal.dart';
import 'package:originguessr/main.dart';
import 'package:originguessr/design.dart';

void main() {
  final atlas = Atlas(
    File('assets/atlas.json').readAsStringSync(),
    File('assets/cards.json').readAsStringSync(),
  );

  Future<Store> start(
    WidgetTester t, {
    Size size = const Size(360, 780),
    double scale = 1,
  }) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = size;
    t.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(() {
      t.view.resetPhysicalSize();
      t.view.resetDevicePixelRatio();
      t.platformDispatcher.clearTextScaleFactorTestValue();
    });
    final store = Store(atlas);
    await t.pumpWidget(OriginApp(store));
    await t.pumpAndSettle();
    return store;
  }

  Future<void> tap(WidgetTester t, String text) async {
    final f = find.text(text).first;
    expect(f, findsOneWidget, reason: text);
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
    expect(t.takeException(), isNull, reason: 'after $text');
  }

  Future<void> close(WidgetTester t) async {
    await t.tap(find.byTooltip('Close trip'));
    await t.pumpAndSettle();
  }

  testWidgets(
    'home to five daily answers, reveal, review, journal and replay',
    (t) async {
      final store = await start(t);
      final daily = Trip.play(atlas, daily: dayKey(DateTime.now()));
      await tap(t, 'Play daily');
      for (final (i, round) in daily.rounds.indexed) {
        if (i == 0) {
          await tap(t, 'Hint −25');
          expect(find.text(round.card.hint), findsOneWidget);
        }
        if (i == 2) {
          await tap(t, 'Skip this round');
        } else {
          await tap(t, round.card.place.name);
        }
        expect(find.text(round.card.note), findsOneWidget);
        await tap(t, i == 4 ? 'See results' : 'Next round');
      }
      expect(store.state.trips.single.points, 375);
      await tap(t, 'Retry missed clues');
      await tap(t, daily.rounds[2].card.place.name);
      await tap(t, 'See results');
      await tap(t, 'Done');
      await tap(t, 'Journal');
      expect(find.textContaining('375 pts'), findsOneWidget);
      await tap(t, 'Play');
      await tap(t, 'Replay daily');
      for (var i = 0; i < 5; i++) {
        await tap(t, 'Skip this round');
        await tap(t, i == 4 ? 'See results' : 'Next round');
      }
      expect(find.textContaining('First score kept'), findsOneWidget);
      await tap(t, 'Done');
      expect(store.state.trips.single.points, 375);
      await tap(t, 'Journal');
      await tap(t, 'Clear journal');
      await tap(t, 'Cancel');
      expect(store.state.trips, isNotEmpty);
      await tap(t, 'Clear journal');
      await tap(t, 'Clear');
      expect(store.state.trips, isEmpty);
    },
  );
  testWidgets('typed answers, bad input, cancel trip, back and restart', (
    t,
  ) async {
    final store = await start(t);
    await tap(t, 'World tour');
    await tap(t, 'Nature');
    await tap(t, 'Asia');
    await tap(t, 'Typed');
    await tap(t, 'Start 4 rounds');
    await t.enterText(find.byType(TextField), '??');
    await tap(t, 'Lock in guess');
    expect(find.text('Choose a country from the list.'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'jap');
    await t.pumpAndSettle();
    await tap(t, 'Japan');
    await tap(t, 'Lock in guess');
    await tap(t, 'Next round');
    await close(t);
    await tap(t, 'Cancel');
    expect(find.text('ROUND 2 OF 4'), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await tap(t, 'End trip');
    expect(store.state.trips, isEmpty);
    await tap(t, 'Start 4 rounds');
    expect(find.text('ROUND 1 OF 4'), findsOneWidget);
  });
  testWidgets('private deck permission, play, delete and no history', (
    t,
  ) async {
    final store = await start(t);
    await tap(t, 'Decks');
    await tap(t, 'New deck');
    await tap(t, 'Save clue');
    expect(store.state.cards, isEmpty);
    final fields = find.byType(TextField);
    for (final (i, s) in [
      'Journeys',
      'Japan',
      'The slopes of Mt Fuji',
      'Travel notes',
    ].indexed) {
      await t.enterText(fields.at(i), s);
      await t.pumpAndSettle();
    }
    await tap(t, 'Save clue');
    expect(store.state.cards, isEmpty);
    await tap(t, 'I wrote this clue and agree to keep it on this device.');
    await tap(t, 'Save clue');
    expect(store.state.cards.single.country, 'Japan');
    await tap(t, 'Play deck');
    await tap(t, 'Start 1 round');
    await tap(t, 'Japan');
    await tap(t, 'See results');
    await tap(t, 'Done');
    expect(store.state.trips, isEmpty);
    expect(store.state.stamps, isEmpty);
    await tap(t, 'Manage cards');
    await tap(t, 'Delete clue');
    await tap(t, 'Cancel');
    expect(store.state.cards, isNotEmpty);
    await tap(t, 'Delete clue');
    await tap(t, 'Delete');
    expect(store.state.cards, isEmpty);
  });
  for (final size in [
    const Size(320, 640),
    const Size(844, 390),
    const Size(900, 1250),
  ]) {
    testWidgets('accessible layout $size at 1.6x text', (t) async {
      await start(t, size: size, scale: 1.6);
      await tap(t, 'Map challenge');
      await tap(t, 'Expert');
      await tap(t, 'Start 5 rounds');
      expect(find.byType(OutlineView), findsOneWidget);
      await tap(t, 'Hint −25');
      await tap(t, 'Skip this round');
      await tap(t, 'Next round');
      await close(t);
      await tap(t, 'End trip');
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await tap(t, 'Journal');
      await tap(t, 'Decks');
      await tap(t, 'New deck');
      await tap(t, 'Save clue');
    });
  }
}
