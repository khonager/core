import 'dart:convert';
import 'dart:math';

typedef Json = Map<String, dynamic>;
const topics = ['Mixed', 'Outlines', 'Landmarks', 'Nature', 'Culture'];
const regions = ['World', 'Africa', 'Americas', 'Asia', 'Europe', 'Oceania'];
const provenance = ['I wrote this clue', 'Voluntary contribution'];
const mapSource =
    'https://www.naturalearthdata.com/downloads/50m-cultural-vectors/50m-admin-0-countries-2/';

String dayKey(DateTime now) => now.toUtc().toIso8601String().substring(0, 10);

bool validDate(String date) {
  final parsed = DateTime.tryParse('${date}T00:00:00Z');
  return date.length == 10 && parsed != null && dayKey(parsed) == date;
}

class Place {
  final String name, iso, region, sub;
  final double lat, lng;
  final List<List<int>> paths;
  Place(Json p)
    : name = p['country'],
      iso = p['iso'],
      region = p['region'],
      sub = p['sub'],
      lat = (p['lat'] as num).toDouble(),
      lng = (p['lng'] as num).toDouble(),
      paths = [for (final line in p['paths']) List<int>.from(line)];
  int distance(Place other) {
    const d = pi / 180;
    final a =
        pow(sin((lat - other.lat) * d / 2), 2) +
        cos(lat * d) *
            cos(other.lat * d) *
            pow(sin((lng - other.lng) * d / 2), 2);
    return (12742 * asin(sqrt(a.clamp(0, 1)))).round();
  }
}

String normalize(String s) {
  var key = s.trim().toLowerCase();
  const folds = {
    'ã': 'a',
    'ç': 'c',
    'ô': 'o',
    'ü': 'u',
    'é': 'e',
    'í': 'i',
    'ñ': 'n',
    'ö': 'o',
    'ı': 'i',
  };
  folds.forEach((a, b) {
    key = key.replaceAll(a, b);
  });
  return key.replaceAll(RegExp('[^a-z0-9]'), '');
}

const aliases = <String, String>{
  'pse': 'Palestine',
  'ssd': 'South Sudan',
  'xkx': 'Kosovo',
  'us': 'United States',
  'unitedstatesofamerica': 'United States',
  'uk': 'United Kingdom',
  'greatbritain': 'United Kingdom',
  'britain': 'United Kingdom',
  'cotedivoire': 'Ivory Coast',
  'turkey': 'Türkiye',
  'czechrepublic': 'Czechia',
  'easttimor': 'Timor-Leste',
  'republicofkorea': 'South Korea',
  'swaziland': 'Eswatini',
  'holland': 'Netherlands',
  'thenetherlands': 'Netherlands',
  'federatedstatesofmicronesia': 'Micronesia',
  'drc': 'Democratic Republic of the Congo',
  'drcongo': 'Democratic Republic of the Congo',
  'burma': 'Myanmar',
  'capeverde': 'Cabo Verde',
  'uae': 'United Arab Emirates',
  'nz': 'New Zealand',
};

class Clue {
  final Place place;
  final String topic, prompt, hint, note, source;
  const Clue(
    this.place,
    this.topic,
    this.prompt,
    this.hint,
    this.note,
    this.source,
  );
  bool get map => topic == 'Outlines';
  bool get local => topic == 'Private';
  String get key => '$topic:${place.iso}';
  factory Clue.outline(Place p) {
    final extra = switch (p.iso) {
      'USA' => 'Here you see the contiguous states.',
      'FRA' => 'This is metropolitan France.',
      'ESP' => 'The Canary Islands are outside this crop.',
      _ => 'The top of this map points north.',
    };
    return Clue(
      p,
      'Outlines',
      'Which country is this?',
      '${p.region} · The name starts with ${p.name[0]}.',
      '${p.name} is in ${p.sub}. $extra',
      mapSource,
    );
  }
}

/// One local clue. A deck is a set of these sharing the same title.
/// Consent is a local attestation, never third-party verification.
class Contribution {
  final String deck, country, clue, source, kind, date;
  final bool permission;
  const Contribution({
    required this.deck,
    required this.country,
    required this.clue,
    required this.source,
    required this.kind,
    required this.date,
    required this.permission,
  });
  factory Contribution.fromJson(Json json) => Contribution(
    deck: json['deck'],
    country: json['country'],
    clue: json['clue'],
    source: json['source'],
    kind: json['kind'],
    date: json['date'],
    permission: json['permission'],
  );
  String? validate(Atlas atlas) {
    if (deck.trim().isEmpty || deck.length > 32)
      return 'Use a deck name up to 32 characters.';
    if (!atlas.places.containsKey(country))
      return 'Choose a country from the list.';
    if (clue.trim().length < 8 || clue.length > 180)
      return 'Use 8–180 characters for the clue.';
    if (source.trim().length < 3 || source.length > 100)
      return 'Add a source or context (3–100 characters).';
    if (!provenance.contains(kind) || !validDate(date) || !permission)
      return 'Confirm permission to save this clue.';
    return null;
  }

  Json toJson() => {
    'deck': deck,
    'country': country,
    'clue': clue,
    'source': source,
    'kind': kind,
    'date': date,
    'permission': permission,
  };
  Clue asClue(Atlas atlas) {
    final p = atlas.places[country]!;
    return Clue(
      p,
      'Private',
      clue,
      '${p.region} · Starts with ${country[0]}.',
      'From your deck · $source',
      '$kind · $date',
    );
  }
}

class Atlas {
  final Map<String, Place> places = {};
  final List<Clue> cards = [];
  final Map<String, Place> _lookup = {};
  Atlas(String geography, String content) {
    for (final item in jsonDecode(geography)) {
      final p = Place(item);
      places[p.name] = p;
      _lookup[normalize(p.name)] = p;
      _lookup[normalize(p.iso)] = p;
      if (p.paths.isNotEmpty) cards.add(Clue.outline(p));
    }
    aliases.forEach((key, value) {
      _lookup[key] = places[value]!;
    });
    for (final c in jsonDecode(content)) {
      final p = places[c['country']]!;
      if (p.region != c['region'] || !topics.contains(c['category']))
        throw FormatException(p.name);
      cards.add(
        Clue(
          p,
          c['category'],
          c['clue'],
          c['hint'],
          c['explanation'],
          c['source'],
        ),
      );
    }
  }
  Place? resolve(String text) => _lookup[normalize(text)];
  List<Place> search(String text) {
    final key = normalize(text);
    if (key.isEmpty) return [];
    return <Place>{
      ?resolve(text),
      ...places.values.where((p) => normalize(p.name).startsWith(key)),
      ...places.values.where((p) => normalize(p.name).contains(key)),
    }.take(5).toList();
  }

  List<Clue> filter(String topic, String region) => cards
      .where(
        (c) =>
            (topic == 'Mixed' || c.topic == topic) &&
            (region == 'World' || c.place.region == region),
      )
      .toList();
}

// Keep the sequence portable across releases of Dart's Random implementation.
class _Draw {
  int _state;
  _Draw(int seed) : _state = seed % 2147483647;
  int pick(int n) {
    if (_state == 0) _state = 1;
    _state = (_state * 48271) % 2147483647;
    return (_state * n) ~/ 2147483647;
  }

  List<T> shuffle<T>(Iterable<T> list) {
    final a = list.toList();
    for (var i = a.length - 1; i > 0; i--) {
      final j = pick(i + 1);
      final x = a[i];
      a[i] = a[j];
      a[j] = x;
    }
    return a;
  }
}

class Round {
  final Clue card;
  final List<Place> options;
  Round(this.card, this.options);
}

class Guess {
  final Clue card;
  final Place? answer;
  final bool hint;
  Guess(this.card, this.answer, this.hint);
  bool get exact => answer == card.place;
  int? get km => answer?.distance(card.place);
  int get points => exact
      ? (hint ? 75 : 100)
      : answer == null
      ? 0
      : (km! <= 1000
            ? 40
            : km! <= 2500
            ? 20
            : 0);
}

class Trip {
  final String topic, region;
  final bool expert, typed, review;
  final String? daily;
  final List<Round> rounds;
  final List<Guess> _answers = [];
  List<Guess> get answers => List.unmodifiable(_answers);
  int index = 0;
  bool hinted = false;
  bool get revealed => _answers.length > index;
  bool get finished => _answers.length == rounds.length;
  int get points => _answers.fold(0, (s, a) => s + a.points);
  int get correct => _answers.where((a) => a.exact).length;
  Round get current => rounds[index];
  bool get local => rounds.first.card.local;
  Trip._(
    this.topic,
    this.region,
    this.expert,
    this.typed,
    this.review,
    this.daily,
    this.rounds,
  );

  factory Trip.play(
    Atlas atlas, {
    int? seed,
    String topic = 'Mixed',
    String region = 'World',
    bool expert = false,
    bool typed = false,
    String? daily,
    List<Clue>? custom,
    bool review = false,
    int length = 5,
  }) {
    if (daily != null) {
      seed = int.parse(daily.replaceAll('-', ''));
      topic = 'Mixed';
      region = 'World';
      typed = false;
      expert = false;
      custom = null;
      length = 5;
      review = false;
    }
    final draw = _Draw(seed ?? Random.secure().nextInt(2147483646) + 1);
    final bank = custom ?? atlas.filter(topic, region);
    if (bank.isEmpty || length < 1) throw ArgumentError('Empty trip');
    final shuffled = draw.shuffle(bank);
    final ordered = <Clue>[];
    if (custom == null && topic == 'Mixed') {
      // Rotate through all the available subjects before repeating a subject.
      final buckets = {
        for (final key in topics.skip(1))
          key: shuffled.where((c) => c.topic == key).toList(),
      };
      while (buckets.values.any((b) => b.isNotEmpty)) {
        for (final key in draw.shuffle(buckets.keys)) {
          if (buckets[key]!.isNotEmpty) ordered.add(buckets[key]!.removeLast());
        }
      }
    } else {
      ordered.addAll(shuffled);
    }
    final seen = <String>{};
    final repeats = <Clue>[];
    final unique = <Clue>[];
    for (final card in ordered) {
      if (seen.add(card.place.name) || custom != null) {
        unique.add(card);
      } else {
        repeats.add(card);
      }
    }
    final rounds = <Round>[];
    for (final card in [...unique, ...repeats].take(length)) {
      final p = card.place;
      final other = draw.shuffle(atlas.places.values.where((q) => q != p));
      final local = other.where((q) => q.region == p.region);
      final options = <Place>[p];
      if (expert || region != 'World') {
        options.addAll(local.take(3));
      } else {
        // Two pairs of countries so the only country in a region is never a tell.
        final away = other.firstWhere((q) => q.region != p.region);
        options.add(local.first);
        options.addAll(other.where((q) => q.region == away.region).take(2));
      }
      rounds.add(Round(card, draw.shuffle(options)));
    }
    return Trip._(topic, region, expert, typed, review, daily, rounds);
  }
  void revealHint() {
    if (!revealed) hinted = true;
  }

  void submit(Place? answer) {
    if (revealed) return;
    _answers.add(Guess(current.card, answer, hinted));
  }

  void advance() {
    if (!revealed || finished) return;
    index++;
    hinted = false;
  }
}
