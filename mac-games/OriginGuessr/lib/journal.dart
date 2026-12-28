import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import 'game.dart';

class Record {
  final String day, label;
  final int points, correct, count;
  final bool daily;
  const Record(
    this.day,
    this.label,
    this.points,
    this.correct,
    this.count,
    this.daily,
  );
  factory Record.read(Json r) {
    final item = Record(
      r['day'],
      r['label'],
      r['points'],
      r['correct'],
      r['count'],
      r['daily'],
    );
    if (item.count < 1 ||
        item.count > 10 ||
        item.points < 0 ||
        item.points > item.count * 100 ||
        item.correct < 0 ||
        item.correct > item.count ||
        !validDate(item.day)) {
      throw const FormatException();
    }
    return item;
  }
  Json toJson() => {
    'day': day,
    'label': label,
    'points': points,
    'correct': correct,
    'count': count,
    'daily': daily,
  };
}

/// Value snapshots ensure failed writes never alter live state.
class Journal {
  final List<Contribution> cards;
  final List<Record> trips;
  final Set<String> stamps;
  final Map<String, int> best;
  const Journal({
    this.cards = const [],
    this.trips = const [],
    this.stamps = const {},
    this.best = const {},
  });
  factory Journal.read(String json, Atlas atlas) {
    final Json data = jsonDecode(json);
    if (data['version'] != 1) throw const FormatException();
    final list = [
      for (final entry in data['cards']) Contribution.fromJson(entry),
    ];
    if (list.any((c) => c.validate(atlas) != null))
      throw const FormatException();
    final trips = [for (final t in data['trips']) Record.read(t)];
    final dates = <String>{};
    final stamps = Set<String>.from(data['stamps']);
    final best = Map<String, int>.from(data['best']);
    final codes = atlas.places.values.map((p) => p.iso).toSet();
    if (trips.length > 50 ||
        trips.any((t) => t.daily && !dates.add(t.day)) ||
        !codes.containsAll(stamps) ||
        best.values.any((v) => v < 0 || v > 1000))
      throw const FormatException();
    return Journal(cards: list, trips: trips, stamps: stamps, best: best);
  }
  String encode() => jsonEncode({
    'version': 1,
    'cards': cards,
    'trips': trips,
    'stamps': stamps.toList(),
    'best': best,
  });
  Journal withCards(List<Contribution> next) =>
      Journal(cards: next, trips: trips, stamps: stamps, best: best);
  Journal clearScores() => Journal(cards: cards);
  Record? dailyScore(String date) =>
      trips.where((t) => t.daily && t.day == date).firstOrNull;
  Journal record(Trip trip, DateTime now) {
    final day = trip.daily ?? dayKey(now);
    if (!trip.finished ||
        trip.local ||
        trip.review ||
        (trip.daily != null && dailyScore(day) != null))
      return this;
    final label = trip.daily != null
        ? 'Daily journey'
        : '${trip.topic} · ${trip.region} · ${trip.typed
              ? "Typed"
              : trip.expert
              ? "Expert"
              : "Classic"}';
    final score = Record(
      day,
      label,
      trip.points,
      trip.correct,
      trip.rounds.length,
      trip.daily != null,
    );
    final key = '$label · ${score.count}';
    final scores = {...best};
    if (trip.points > (best[key] ?? -1)) scores[key] = trip.points;
    final all = [score, ...trips];
    // Retain today's daily result even after many practice trips.
    final recent = all.take(50).toList();
    for (final old in all.skip(50)) {
      if (old.daily && old.day == dayKey(now)) {
        recent.last = old;
        break;
      }
    }
    return Journal(
      cards: cards,
      trips: recent,
      best: scores,
      stamps: {
        ...stamps,
        for (final a in trip.answers)
          if (a.exact) a.card.place.iso,
      },
    );
  }
}

class Store {
  final Atlas atlas;
  final File? file;
  Journal state;
  Store(this.atlas, {this.file, this.state = const Journal()});
  static Future<Store> open(Atlas atlas) async {
    final path = await const MethodChannel('origin/storage')
        .invokeMethod<String>('folder');
    if (path == null || path.isEmpty) throw const FileSystemException();
    return load(atlas, File('$path/journal.v1'));
  }

  static Future<Store> load(Atlas atlas, File file) async {
    final temp = File('${file.path}.tmp');
    if (await temp.exists()) await temp.delete();
    return Store(
      atlas,
      file: file,
      state: await file.exists()
          ? Journal.read(await file.readAsString(), atlas)
          : const Journal(),
    );
  }

  bool _busy = false;
  Future<bool> save(Journal next) async {
    if (_busy) return false;
    _busy = true;
    try {
      final dest = file;
      if (dest != null) {
        final temp = File('${dest.path}.tmp');
        await temp.writeAsString(next.encode(), flush: true);
        await temp.rename(dest.path);
      }
      state = next;
      return true;
    } on FileSystemException {
      try {
        final temp = File('${file!.path}.tmp');
        if (await temp.exists()) await temp.delete();
      } on FileSystemException {
        /* Startup retries cleanup before opening the journal. */
      }
      return false;
    } finally {
      _busy = false;
    }
  }
}
