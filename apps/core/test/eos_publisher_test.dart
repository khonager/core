import 'dart:convert';

import 'package:core_app/domain/game_feed.dart';
import 'package:flutter_test/flutter_test.dart';

import '../tool/publish_games.dart' as publisher;

Map<String, dynamic> row(int minor) => {
  'id': 'elemental',
  'version': '0.$minor.0',
  'tag': 'elemental-0.$minor.0-dev.1',
  'sha': 'a' * 40,
  'assets': [
    {
      'name': 'Elemental-Crossing-v0.$minor-Linux.tar.gz',
      'id': minor,
      'size': 100,
      'digest': 'sha256:${'b' * 64}',
    },
  ],
};

void main() {
  test(
    'rolls eight exact EOS rows, latest inclusive, with one revision per release',
    () {
      var raw = EosHistory.empty;
      for (var i = 40; i <= 49; i++) {
        raw = publisher.appendEosHistory(raw, row(i))!;
        expect(publisher.appendEosHistory(raw, row(i)), isNull);
      }
      final history = EosHistory.parse(raw);
      expect(history.revision, 10);
      expect(history.entries.length, 8);
      expect(history.entries.keys.first, '0.42.0');
      expect(history.entries.keys.last, '0.49.0');
      expect(jsonDecode(raw)['games'].last, row(49));
    },
  );

  test(
    'rejects backfill, mutated retry, duplicated IDs and invalid history',
    () {
      final raw = publisher.appendEosHistory(EosHistory.empty, row(41))!;
      final reused = row(42);
      reused['assets'].first['id'] = 41;
      for (final bad in [row(40), row(41)..['sha'] = 'c' * 40, reused]) {
        expect(
          () => publisher.appendEosHistory(raw, bad),
          throwsFormatException,
        );
      }
      expect(
        () => publisher.appendEosHistory('{}', row(42)),
        throwsFormatException,
      );
    },
  );

  test(
    'dry run never writes and interrupted publication safely retries',
    () async {
      var raw = EosHistory.empty;
      final calls = <String>[];
      Future<void> run(bool publish, {bool fail = false}) async {
        final updated = publisher.appendEosHistory(raw, row(41));
        await publisher.publishUpdates(
          publish: publish,
          history: updated == null
              ? null
              : (path: 'history', sha: '1', data: updated),
          games: (path: 'games', sha: '2', data: 'target'),
          put: (write) async {
            calls.add(write.path);
            if (write.path == 'history') {
              raw = write.data;
            } else if (fail) {
              throw StateError('concurrent edit');
            }
          },
        );
      }

      await run(false);
      expect(calls, isEmpty);
      await expectLater(run(true, fail: true), throwsStateError);
      expect(calls, ['history', 'games']);
      await run(true);
      expect(calls, ['history', 'games', 'games']);
      expect(EosHistory.parse(raw).revision, 1);
    },
  );

  test('history conflict prevents games publication', () async {
    final calls = <String>[];
    await expectLater(
      publisher.publishUpdates(
        publish: true,
        history: (path: 'history', sha: '1', data: 'row'),
        games: (path: 'games', sha: '2', data: 'target'),
        put: (write) async {
          calls.add(write.path);
          throw StateError('conflict');
        },
      ),
      throwsStateError,
    );
    expect(calls, ['history']);
  });

  test('Mac releases are separate from Linux and Windows', () {
    expect(
      publisher.isMacArchive('Elemental-Crossing-v0.41-macOS-universal.zip'),
      isTrue,
    );
    expect(publisher.isMacArchive('ShadowStrikeArena-0.5.5-macOS.zip'), isTrue);
    expect(
      publisher.isMacArchive('Elemental-Crossing-v0.41-Windows.zip'),
      isFalse,
    );
    expect(
      publisher.isMacArchive('Elemental-Crossing-v0.41.delta.json'),
      isFalse,
    );
  });
}
