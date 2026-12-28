import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:originguessr/game.dart';
import 'package:originguessr/journal.dart';

const day = '2026-12-26';
final now = DateTime.utc(2026, 12, 26, 12);
const card = Contribution(
  deck: 'Private notebook',
  country: 'Japan',
  clue: 'A snow-covered peak above Lake Kawaguchi.',
  source: 'My field notes',
  kind: 'I wrote this clue',
  date: day,
  permission: true,
);

Atlas newAtlas() => Atlas(
  File('assets/atlas.json').readAsStringSync(),
  File('assets/cards.json').readAsStringSync(),
);

Trip finish(Trip trip, {bool skip = false}) {
  for (final round in trip.rounds) {
    trip.submit(skip ? null : round.card.place);
    trip.advance();
  }
  expect(trip.finished, isTrue);
  return trip;
}

List<String> itinerary(Trip trip) => [
  for (final r in trip.rounds)
    r.card.key + '/' + r.options.map((o) => o.iso).join(','),
];

Place point(double longitude) => Place({
  'country': 'Point',
  'iso': 'ZZZ',
  'region': 'World',
  'sub': 'Equator',
  'lat': 0,
  'lng': longitude,
  'paths': [],
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final atlas = newAtlas();

  group('Offline atlas', () {
    test(
      'place names and codes round-trip, coordinates and rings are valid',
      () {
        final places = atlas.places.values;
        expect(places.length, 197);
        expect(places.map((p) => p.iso).toSet(), hasLength(places.length));
        final maps = atlas.cards.where((c) => c.map);
        expect(
          maps.map((c) => c.place).toSet(),
          equals(places.where((p) => p.paths.isNotEmpty).toSet()),
        );
        for (final p in places) {
          expect(atlas.resolve(p.name), same(p));
          expect(atlas.resolve(p.iso), same(p));
          expect(p.iso, matches(RegExp(r'^[A-Z]{3}$')));
          expect(regions.skip(1), contains(p.region));
          expect(p.sub.trim(), isNotEmpty);
          expect(p.lat, inInclusiveRange(-90, 90));
          expect(p.lng, inInclusiveRange(-180, 180));
          expect(p.distance(p), 0);
          if (p.paths.isEmpty) continue;
          final coordinates = p.paths.expand((ring) => ring);
          expect(coordinates.reduce(math.min), 0, reason: p.name);
          expect(
            coordinates.reduce(math.max),
            inInclusiveRange(990, 1000),
            reason: p.name,
          );
          for (final ring in p.paths) {
            expect(ring.length.isEven, isTrue, reason: p.name);
            expect(ring.length, greaterThanOrEqualTo(8), reason: p.name);
            expect(ring.take(2), ring.skip(ring.length - 2), reason: p.name);
            var area2 = 0;
            for (int i = 0; i + 3 < ring.length; i += 2) {
              area2 += ring[i] * ring[i + 3] - ring[i + 1] * ring[i + 2];
            }
            expect(area2, isNot(0), reason: p.name);
          }
        }
      },
    );

    test(
      'bundled cards have distinct IDs, documented sources and no answer leaks',
      () {
        final sources = File('SOURCES.md').readAsStringSync();
        final text = atlas.cards.where((c) => !c.map);
        expect(text.map((c) => c.place.name).toSet(), hasLength(60));
        expect(text.map((c) => c.source).toSet(), hasLength(text.length));
        expect(
          atlas.cards.map((c) => c.key).toSet(),
          hasLength(atlas.cards.length),
        );
        for (final c in atlas.cards) {
          expect(c.local, isFalse);
          expect(
            [
              c.prompt,
              c.note,
              c.hint,
            ].every((field) => field.trim().isNotEmpty),
            isTrue,
          );
          final uri = Uri.parse(c.source);
          expect(uri.scheme, 'https');
          expect(uri.userInfo, isEmpty);
          if (c.map) {
            expect(c.source, mapSource);
            expect(uri.host, 'www.naturalearthdata.com');
            expect(c.place.paths, isNotEmpty);
          } else {
            expect(['whc.unesco.org', 'ich.unesco.org'], contains(uri.host));
            expect(sources, contains('](' + c.source + ')'));
            expect(c.prompt.length, lessThanOrEqualTo(115));
            expect(c.hint.length, lessThanOrEqualTo(85));
            expect(c.note.length, lessThanOrEqualTo(155));
          }
          expect(
            normalize(c.prompt + ' ' + c.hint),
            isNot(contains(normalize(c.place.name))),
            reason: c.key,
          );
        }
      },
    );

    test('type answers by name, acronym or alias, including accented text', () {
      for (final entry in {
        ...aliases,
        ' u.S.A. ': 'United States',
        'U. K.': 'United Kingdom',
        'TRINIDAD and Tobago': 'Trinidad and Tobago',
        'Côte d’Ivoire': 'Ivory Coast',
        'TuRkİye': 'Türkiye',
        'São Tomé and Príncipe': 'São Tomé and Principe',
        'The Netherlands': 'Netherlands',
        'DR Congo': 'Democratic Republic of the Congo',
      }.entries) {
        expect(atlas.resolve(entry.key)?.name, entry.value, reason: entry.key);
        expect(atlas.search(entry.key).first.name, entry.value);
      }
      for (final text in ['', '    ', '?!', 'Atlantis']) {
        expect(atlas.search(text), isEmpty);
        expect(atlas.resolve(text), isNull);
      }
      expect(atlas.resolve('cong'), isNull);
      expect(
        atlas.search('cong').map((p) => p.iso),
        unorderedEquals(['COG', 'COD']),
      );
      expect(atlas.search('Niger').first.name, 'Niger');
      expect(atlas.search('a').toSet(), hasLength(5));
      expect(atlas.search('a').every((p) => p.name.startsWith('A')), isTrue);
    });
  });

  group('Round selection', () {
    test('all filter combinations work and small decks end without duplicate cards', () {
      for (final topic in topics) {
        for (final region in regions) {
          final bank = atlas.filter(topic, region);
          expect(bank, isNotEmpty, reason: '$topic / $region');
          if (topic != 'Mixed' && topic != 'Outlines') {
            expect(bank, hasLength(region == 'World' ? 20 : 4));
          }
          final trip = Trip.play(
            atlas,
            seed: 42,
            topic: topic,
            region: region,
            length: 10,
          );
          expect(trip.rounds, hasLength(math.min(10, bank.length)));
          expect(
            trip.rounds.map((r) => r.card).toSet(),
            hasLength(trip.rounds.length),
          );
          final distinct = bank.map((c) => c.place).toSet().length;
          expect(
            trip.rounds.map((r) => r.card.place).toSet(),
            hasLength(math.min(10, distinct)),
          );
          for (final r in trip.rounds) {
            expect(bank, contains(r.card));
            if (topic != 'Mixed') expect(r.card.topic, topic);
            if (region != 'World') {
              expect(r.card.place.region, region);
              expect(r.options.every((p) => p.region == region), isTrue);
            }
          }
        }
      }
      expect(() => Trip.play(atlas, custom: []), throwsArgumentError);
      expect(() => Trip.play(atlas, topic: 'Missing'), throwsArgumentError);
      expect(() => Trip.play(atlas, length: 0), throwsArgumentError);
    });

    test(
      'classic uses region pairs, expert stays local and all slots can win',
      () {
        for (final expert in [false, true]) {
          final slots = List.filled(4, 0);
          for (var seed = 1; seed <= 64; seed++) {
            final trip = Trip.play(
              atlas,
              seed: seed,
              expert: expert,
              length: 10,
            );
            for (final r in trip.rounds) {
              expect(r.options, hasLength(4));
              expect(r.options.toSet(), hasLength(4));
              expect(r.options, contains(r.card.place));
              slots[r.options.indexOf(r.card.place)]++;
              final counts = <String, int>{};
              for (final o in r.options) {
                counts[o.region] = (counts[o.region] ?? 0) + 1;
              }
              expect(counts.values, unorderedEquals(expert ? [4] : [2, 2]));
            }
          }
          // Broad limits detect a pinned or overwhelmingly favoured slot.
          expect(slots, everyElement(inInclusiveRange(100, 220)));
        }
      },
    );

    test(
      'daily is portable across reloading, ignores settings and uses UTC',
      () {
        expect(dayKey(DateTime.parse('2026-12-27T00:15:00+02:00')), day);
        expect(
          dayKey(DateTime.parse('2026-12-26T23:15:00-02:00')),
          '2026-12-27',
        );
        final trip = Trip.play(
          atlas,
          daily: day,
          seed: 8,
          custom: [card.asClue(atlas)],
          topic: 'Culture',
          region: 'Europe',
          expert: true,
          typed: true,
          length: 1,
          review: true,
        );
        expect(trip.daily, day);
        expect(trip.topic, 'Mixed');
        expect(trip.region, 'World');
        expect(trip.typed || trip.expert || trip.local || trip.review, isFalse);
        expect(trip.rounds, hasLength(5));
        expect(itinerary(trip), itinerary(Trip.play(newAtlas(), daily: day)));
        expect(
          itinerary(trip),
          isNot(itinerary(Trip.play(atlas, daily: '2026-12-27'))),
        );
      },
    );

    test('separate local prompts for one country survive shuffling', () {
      final first = card.asClue(atlas);
      final second = Contribution.fromJson({
        ...card.toJson(),
        'clue': 'A mountain near Tokyo.',
      }).asClue(atlas);
      final trip = Trip.play(
        atlas,
        seed: 1,
        custom: [first, second],
        typed: true,
      );
      expect(trip.typed, isTrue);
      expect(trip.local, isTrue);
      expect(
        trip.rounds.map((r) => r.card.prompt),
        unorderedEquals([first.prompt, second.prompt]),
      );
    });
  });

  group('Scoring', () {
    test(
      'great-circle distance handles the date line, antipodes and thresholds',
      () {
        expect(point(179).distance(point(-179)), 222);
        expect(point(-179).distance(point(179)), 222);
        expect(point(0).distance(point(180)), 20015);
        final c = Clue.outline(point(0));
        for (final entry in {1000: 40, 1001: 20, 2500: 20, 2501: 0}.entries) {
          final other = point(entry.key * 180 / (6371 * math.pi));
          final guess = Guess(c, other, false);
          expect(guess.exact, isFalse);
          expect(guess.km, entry.key);
          expect(guess.points, entry.value);
        }
        expect(Guess(c, null, true).km, isNull);
        expect(Guess(c, null, true).points, 0);
      },
    );

    test('double submits and advances cannot skip or rescore a round', () {
      final t = Trip.play(atlas, seed: 2, length: 3);
      t.advance();
      expect(t.index, 0);
      t.revealHint();
      t.revealHint();
      t.submit(t.current.card.place);
      t.submit(null);
      expect(t.revealed, isTrue);
      expect(t.answers.single.hint, isTrue);
      expect(t.answers.single.km, 0);
      expect(t.points, 75);
      t.advance();
      t.advance();
      expect(t.index, 1);
      expect(t.hinted || t.revealed, isFalse);
      t.submit(null);
      t.revealHint();
      t.submit(t.current.card.place);
      expect(t.hinted, isFalse);
      expect(t.answers.last.points, 0);
      t.advance();
      t.submit(t.current.card.place);
      t.advance();
      t.submit(null);
      expect(t.index, 2);
      expect(t.finished, isTrue);
      expect(t.correct, 2);
      expect(t.points, 175);
      expect(() => t.answers.clear(), throwsUnsupportedError);
      final fresh = Trip.play(atlas, seed: 2, length: 3);
      expect(itinerary(fresh), itinerary(t));
      expect(fresh.answers, isEmpty);
      expect(fresh.hinted || fresh.revealed || fresh.finished, isFalse);
    });
  });

  group('Local journal', () {
    test('provenance and consent must survive validation and decoding', () {
      for (final kind in provenance) {
        final valid = Contribution.fromJson({...card.toJson(), 'kind': kind});
        expect(valid.validate(atlas), isNull);
        final copy = Journal.read(
          Journal(cards: [valid]).encode(),
          atlas,
        ).cards.single;
        expect(copy.toJson(), valid.toJson());
        expect(copy.asClue(atlas).source, contains(kind));
      }
      for (final patch in <Json>[
        {'permission': false},
        {'kind': 'Unverified'},
        {'country': 'Unknown'},
        {'source': '  '},
        {'source': 'x' * 101},
        {'deck': ' '},
        {'deck': 'd' * 33},
        {'clue': 'Too few'},
        {'clue': 'x' * 181},
        {'date': 'tomorrow'},
        {'date': '2026-02-31'},
      ]) {
        final invalid = Contribution.fromJson({...card.toJson(), ...patch});
        expect(invalid.validate(atlas), isNotNull, reason: '$patch');
        expect(
          () => Journal.read(Journal(cards: [invalid]).encode(), atlas),
          throwsFormatException,
        );
      }
    });

    test(
      'unfinished, review and private games never affect scores or stamps',
      () {
        const journal = Journal(cards: [card]);
        final cancelled = Trip.play(atlas, seed: 3);
        cancelled.submit(cancelled.current.card.place);
        for (final trip in [
          cancelled,
          finish(Trip.play(atlas, seed: 2, review: true)),
          finish(Trip.play(atlas, seed: 3, custom: [card.asClue(atlas)])),
        ]) {
          expect(journal.record(trip, now), same(journal));
        }
        expect(journal.withCards([]).encode(), const Journal().encode());
      },
    );

    test(
      'first daily stays recorded through restart and 50+ practice games',
      () {
        final daily = finish(Trip.play(atlas, daily: day), skip: true);
        var journal = const Journal().record(daily, now);
        final replay = finish(Trip.play(atlas, daily: day));
        expect(journal.dailyScore(day)?.points, 0);
        expect(journal.record(replay, now), same(journal));
        expect(journal.stamps, isEmpty);
        final practice = finish(Trip.play(atlas, seed: 9));
        for (var i = 0; i < 55; i++) {
          journal = journal.record(practice, now);
        }
        final copy = Journal.read(journal.encode(), atlas);
        expect(copy.trips, hasLength(50));
        expect(copy.trips.where((t) => t.daily), hasLength(1));
        expect(copy.dailyScore(day)?.points, 0);
        expect(copy.record(replay, now), same(copy));
        final tomorrow = now.add(const Duration(days: 1));
        final next = finish(Trip.play(atlas, daily: dayKey(tomorrow)));
        final updated = copy.record(next, tomorrow);
        expect(updated.dailyScore(dayKey(tomorrow))?.points, 500);
        expect(updated.trips, hasLength(50));
      },
    );

    test(
      'personal bests keep mode and length separate and clearing keeps decks',
      () {
        final full = finish(Trip.play(atlas, seed: 1));
        var j = const Journal(cards: [card]).record(full, now);
        expect(j.stamps, full.answers.map((a) => a.card.place.iso).toSet());
        j = j.record(finish(Trip.play(atlas, seed: 2), skip: true), now);
        expect(j.trips.first.points, 0);
        expect(j.best.values.single, 500);
        for (final trip in [
          Trip.play(atlas, seed: 1, typed: true),
          Trip.play(atlas, seed: 1, expert: true),
          Trip.play(atlas, seed: 1, length: 3),
          Trip.play(atlas, seed: 1, topic: 'Landmarks'),
        ]) {
          j = j.record(finish(trip), now);
        }
        expect(j.best.values, unorderedEquals([500, 500, 500, 300, 500]));
        expect(j.clearScores().encode(), const Journal(cards: [card]).encode());
      },
    );

    test('corrupt scores, calendars, history and versions are rejected', () {
      final Json empty = jsonDecode(const Journal().encode());
      final valid = const Record(
        day,
        'Daily journey',
        100,
        1,
        5,
        true,
      ).toJson();
      for (final bad in <Json>[
        {'version': 2},
        {
          'stamps': ['INVALID'],
        },
        {
          'best': {'Daily journey · 5': -1},
        },
        {
          'best': {'Daily journey · 5': 1001},
        },
        {
          'trips': [valid, valid],
        },
        {
          'trips': List.filled(51, {...valid, 'daily': false}),
        },
        for (final patch in <Json>[
          {'day': 'missing'},
          {'day': '2026-02-31'},
          {'points': -1},
          {'points': 501},
          {'count': 0},
          {'count': 11},
          {'correct': -1},
          {'correct': 6},
        ])
          {
            'trips': [
              {...valid, ...patch},
            ],
          },
      ]) {
        expect(
          () => Journal.read(jsonEncode({...empty, ...bad}), atlas),
          throwsFormatException,
          reason: '$bad',
        );
      }
    });
  });

  group('Journal on disk', () {
    late Directory directory;
    late File file;
    const channel = MethodChannel('origin/storage');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    setUp(() async {
      directory = await Directory.systemTemp.createTemp('originguessr-test-');
      file = File(directory.path + '/journal.v1');
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'folder');
        return directory.path;
      });
    });
    tearDown(() async {
      messenger.setMockMethodCallHandler(channel, null);
      await directory.delete(recursive: true);
    });

    test(
      'open, save, reload, delete a deck and recover without private remnants',
      () async {
        final store = await Store.open(atlas);
        expect(store.state.cards, isEmpty);
        final score = store.state.record(
          finish(Trip.play(atlas, daily: day)),
          now,
        );
        expect(await store.save(score.withCards([card])), isTrue);
        final stale = File(file.path + '.tmp');
        await stale.writeAsString('interrupted write');
        final fresh = await Store.open(newAtlas());
        expect(stale.existsSync(), isFalse);
        expect(fresh.state.cards.single.toJson(), card.toJson());
        expect(fresh.state.dailyScore(day)?.points, 500);
        expect(await fresh.save(fresh.state.withCards([])), isTrue);
        final clean = await Store.load(atlas, file);
        expect(clean.state.encode(), score.encode());
        expect(directory.listSync().map((entry) => entry.path), [file.path]);
        final text = await file.readAsString();
        for (final field in [card.clue, card.deck, card.source, card.kind]) {
          expect(text, isNot(contains(field)));
        }
      },
    );

    test(
      'a failed or overlapping save preserves the last completed state',
      () async {
        final store = await Store.load(atlas, file);
        const old = Journal(cards: [card]);
        final pending = store.save(old);
        expect(await store.save(const Journal()), isFalse);
        expect(await pending, isTrue);
        // A directory at the temporary file path is unwritable even under root.
        final obstruction = await Directory(file.path + '.tmp').create();
        expect(await store.save(const Journal()), isFalse);
        expect(store.state, same(old));
        expect(await file.readAsString(), old.encode());
        await obstruction.delete();
        expect(await store.save(const Journal()), isTrue);
        expect((await Store.open(atlas)).state.cards, isEmpty);
      },
    );

    test('an interrupted rename cannot recover a rejected private deck', () async {
      final store = await Store.load(atlas, file);
      // The write to journal.v1.tmp succeeds, but replacing a directory fails.
      final obstruction = await Directory(file.path).create();
      expect(await store.save(const Journal(cards: [card])), isFalse);
      expect(store.state.cards, isEmpty);
      expect(File(file.path + ".tmp").existsSync(), isFalse);
      await obstruction.delete();
      final restarted = await Store.open(atlas);
      expect(restarted.state.cards, isEmpty);
      expect(directory.listSync(), isEmpty);
    });

    test(
      'truncated JSON remains untouched and missing storage fails closed',
      () async {
        await file.writeAsString('{"version":1,');
        await expectLater(Store.open(atlas), throwsFormatException);
        expect(await file.readAsString(), '{"version":1,');
        messenger.setMockMethodCallHandler(channel, (_) async => '');
        await expectLater(
          Store.open(atlas),
          throwsA(isA<FileSystemException>()),
        );
      },
    );
  });
}
