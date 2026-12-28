import 'dart:async';
import 'dart:io';

import 'material.dart';

import 'package:flutter/services.dart';

import 'game.dart';
import 'design.dart';
import 'journal.dart';
import 'play.dart';
import 'decks.dart';
import 'poster.dart';

Future<void> main() async {
  final binding = WidgetsFlutterBinding.ensureInitialized();
  final geography = await rootBundle.loadString('assets/atlas.json');
  final content = await rootBundle.loadString('assets/cards.json');
  final atlas = Atlas(geography, content);
  final smoke = Platform.isMacOS && Platform.environment['ORIGIN_SMOKE'] == '1';
  final Store store;
  try {
    store = await Store.open(atlas);
  } catch (_) {
    if (smoke) rethrow;
    runApp(OriginApp(Store(atlas), temporary: true));
    return;
  }
  if (smoke) await verifyMacStartup(store, geography, content);
  runApp(OriginApp(store));
  if (smoke) {
    await binding.waitUntilFirstFrameRasterized;
    stdout.writeln('ORIGIN_FIRST_FRAME_OK');
    await stdout.flush();
  }
}

// Probe a separate, disposable journal directory. Never change a player's data.
Future<void> verifyMacStartup(
  Store store,
  String geography,
  String content,
) async {
  final folder = store.file?.parent;
  if (folder == null ||
      store.atlas.places.length != 197 ||
      store.atlas.cards.length != 173 ||
      await const MethodChannel('origin/storage')
              .invokeMethod<bool>('verifyDeck', [geography, content]) !=
          true) {
    throw StateError('Deck or storage check failed.');
  }
  final probe = await folder.createTemp('.origin-check-');
  try {
    final file = File('${probe.path}/journal.v1');
    final test = await Store.load(store.atlas, file);
    if (!await test.save(const Journal()) ||
        !await file.exists() ||
        (await Store.load(store.atlas, file)).state.encode() !=
            const Journal().encode()) {
      throw StateError('The local journal could not be verified.');
    }
  } finally {
    await probe.delete(recursive: true);
  }
}

class OriginApp extends StatelessWidget {
  final Store store;
  final bool temporary;
  const OriginApp(this.store, {super.key, this.temporary = false});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'OriginGuessr',
    debugShowCheckedModeBanner: false,
    theme: gameTheme(),
    home: Home(store, temporary: temporary),
  );
}

class Home extends StatefulWidget {
  final Store store;
  final bool temporary;
  const Home(this.store, {super.key, this.temporary = false});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> with WidgetsBindingObserver {
  int tab = 0;
  Store get store => widget.store;
  late String today = dayKey(DateTime.now());
  Timer? timer;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    timer = Timer.periodic(const Duration(minutes: 1), (_) => refreshDay());
  }

  void refreshDay() {
    final key = dayKey(DateTime.now());
    if (key != today) setState(() => today = key);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) refreshDay();
  }

  @override
  void dispose() {
    timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> startDaily() async {
    refreshDay();
    await play(context, store, Trip.play(store.atlas, daily: today));
    if (mounted) setState(() {});
  }

  Future<void> practice(String topic) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => Setup(store, topic: topic)),
    );
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final daily = store.state.dailyScore(today);
    final date = DateTime.parse(today);
    final month = const [
      'JAN',
      'FEB',
      'MAR',
      'APR',
      'MAY',
      'JUN',
      'JUL',
      'AUG',
      'SEP',
      'OCT',
      'NOV',
      'DEC',
    ][date.month - 1];
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 66,
        titleSpacing: 18,
        title: Semantics(
          header: true,
          child: Row(
            children: [
              const Icon(Icons.public, size: 29, color: clay),
              const SizedBox(width: 8),
              Flexible(
                child: Text.rich(
                  TextSpan(
                    text: 'Origin',
                    children: [
                      TextSpan(
                        text: 'Guessr',
                        style: heading.copyWith(color: clay),
                      ),
                    ],
                  ),
                  style: heading,
                ),
              ),
            ],
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'How to play',
            icon: const Icon(Icons.help_outline_rounded),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => const Guide()),
            ),
          ),
          const SizedBox(width: 7),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        height: 72,
        selectedIndex: tab,
        onDestinationSelected: (i) => setState(() => tab = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.explore_outlined),
            selectedIcon: Icon(Icons.explore),
            label: 'Play',
          ),
          NavigationDestination(
            icon: Icon(Icons.auto_stories_outlined),
            selectedIcon: Icon(Icons.auto_stories),
            label: 'Journal',
          ),
          NavigationDestination(
            icon: Icon(Icons.style_outlined),
            selectedIcon: Icon(Icons.style),
            label: 'Decks',
          ),
        ],
      ),
      body: Column(
        children: [
          if (widget.temporary)
            const Padding(
              padding: EdgeInsets.all(8),
              child: Text(
                'Storage unavailable. Scores last this session only. Saved data stays untouched.',
                style: detail,
              ),
            ),
          Expanded(
            child: switch (tab) {
              1 => LogBook(store),
              2 =>
                widget.temporary
                    ? const Center(
                        child: Text('Restore local storage to manage decks.'),
                      )
                    : DeckShelf(store),
              _ => PageBody([
                Panel(
                  padding: 0,
                  color: pine,
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const AspectRatio(
                        aspectRatio: 2.5,
                        child: TravelPoster(),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(17, 15, 17, 17),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              '${date.day} $month  /  ${daily == null ? "5 ROUNDS" : "FIRST SCORE  ${daily.points} / 500"}',
                              style: label.copyWith(color: gold),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Daily journey',
                              style: heading.copyWith(
                                color: paper,
                                fontSize: 29,
                              ),
                            ),
                            gap,
                            FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: gold,
                                foregroundColor: pine,
                              ),
                              onPressed: startDaily,
                              icon: Icon(
                                daily == null
                                    ? Icons.arrow_forward_rounded
                                    : Icons.replay_rounded,
                              ),
                              label: Text(
                                daily == null ? 'Play daily' : 'Replay daily',
                              ),
                              iconAlignment: IconAlignment.end,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                space,
                const Text('FREE PLAY', style: label),
                const SizedBox(height: 10),
                RouteTile(
                  'World tour',
                  '${store.atlas.cards.length} clues · Pick a subject',
                  Icons.travel_explore_rounded,
                  () => practice('Mixed'),
                ),
                const SizedBox(height: 10),
                RouteTile(
                  'Map challenge',
                  '${store.atlas.filter("Outlines", "World").length} country outlines',
                  Icons.map_outlined,
                  () => practice('Outlines'),
                  orange: true,
                ),
                gap,
                Text(
                  '${store.state.stamps.length} countries collected · Offline',
                  style: detail,
                  textAlign: TextAlign.center,
                ),
              ]),
            },
          ),
        ],
      ),
    );
  }
}

class LogBook extends StatefulWidget {
  final Store store;
  const LogBook(this.store, {super.key});
  @override
  State<LogBook> createState() => _LogState();
}

class _LogState extends State<LogBook> {
  Future<void> clear() async {
    if (!await confirm(
      context,
      'Clear the journal?',
      'This erases your scores, collected countries and daily results. Your decks will stay here.',
      'Clear',
    ))
      return;
    final ok = await widget.store.save(widget.store.state.clearScores());
    if (!mounted) return;
    if (ok) {
      setState(() {});
    } else {
      notice(context, 'Could not save this change.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.store.state;
    final all = widget.store.atlas.cards.map((c) => c.place).toSet().toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    return PageBody([
      const Text('Travel journal', style: heading),
      gap,
      Panel(
        color: pine,
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('COUNTRIES COLLECTED', style: label.copyWith(color: gold)),
            gap,
            Text(
              '${data.stamps.length} / ${all.length}',
              style: heading.copyWith(fontSize: 38, color: paper),
            ),
            gap,
            LinearProgressIndicator(
              borderRadius: small,
              backgroundColor: muted,
              color: gold,
              minHeight: 8,
              value: data.stamps.length / all.length,
            ),
            gap,
            Text(
              'Get a country right to add it here.',
              style: body.copyWith(color: paper),
            ),
          ],
        ),
      ),
      if (data.stamps.isNotEmpty)
        ExpansionTile(
          title: const Text('My countries', style: strong),
          tilePadding: EdgeInsets.zero,
          children: [
            Wrap(
              spacing: 6,
              children: [
                for (final p in all)
                  if (data.stamps.contains(p.iso))
                    Chip(label: Text(p.name), backgroundColor: mist),
              ],
            ),
          ],
        ),
      if (data.best.isNotEmpty)
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: const Text('Personal bests', style: strong),
          children: [
            for (final e in data.best.entries)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('${e.key} rounds'),
                trailing: Text('${e.value} pts', style: strong),
              ),
          ],
        ),
      space,
      const Text('RECENT TRIPS', style: label),
      gap,
      if (data.trips.isEmpty)
        const Text(
          'Finish a daily or practice trip to see your scores here.',
          style: body,
        ),
      for (final t in data.trips) ...[
        Text(t.label, style: strong),
        const SizedBox(height: 4),
        Text(
          '${t.day} · ${t.correct}/${t.count} right · ${t.points} pts',
          style: detail,
        ),
        const Divider(height: 28),
      ],
      if (data.trips.isNotEmpty)
        TextButton(
          onPressed: clear,
          child: const Text('Clear journal', style: TextStyle(color: clay)),
        ),
    ]);
  }
}

class Guide extends StatelessWidget {
  const Guide({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('How to play')),
    body: PageBody([
      const Text('Find the country', style: heading),
      gap,
      const Text(
        'Read the clue or study the outline. Pick one of four countries or use Typed in practice. For a text-only game, choose Landmarks, Culture or Nature.',
        style: body,
      ),
      space,
      const Text('POINTS', style: label),
      gap,
      const Text(
        '100 for a correct guess, or 75 after a hint. A miss within 1,000 km earns 40 points. Within 2,500 km earns 20. A skip earns zero.',
        style: body,
      ),
      gap,
      const Text(
        'Approximate distances are between country labels on a map. They don’t measure borders or use your location.',
        style: detail,
      ),
      space,
      const Text('EVERY DAY', style: label),
      gap,
      const Text(
        'Five clues change at midnight UTC. Only your first completed daily score counts. Replays, retries and private games stay out of the journal.',
        style: body,
      ),
      space,
      const Text('PLACES & PEOPLE', style: label),
      gap,
      const Text(
        'Culture travels across borders. These clues ask where a place or documented tradition can be found. Appearance doesn’t tell you someone’s nationality or ancestry. Those are different things.',
        style: body,
      ),
      space,
      const Text('SOURCES', style: label),
      gap,
      const Text(
        'Each reveal includes its reference. Text clues draw on UNESCO records. Simplified outlines and map labels come from Natural Earth. Smaller islands and remote territories may be omitted. Borders are illustrative.',
        style: body,
      ),
      gap,
      TextButton(
        onPressed: () => showLicensePage(
          context: context,
          applicationName: 'OriginGuessr',
          applicationVersion: '1.0.0',
        ),
        child: const Text('Software licenses'),
      ),
    ]),
  );
}
