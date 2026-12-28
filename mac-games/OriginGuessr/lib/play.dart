import 'dart:math';

import 'material.dart';

import 'game.dart';
import 'design.dart';
import 'journal.dart';

Future<void> play(BuildContext context, Store store, Trip trip) async {
  await Navigator.push(
    context,
    MaterialPageRoute<void>(builder: (_) => PlayScreen(store, trip)),
  );
}

class Setup extends StatefulWidget {
  final Store store;
  final String? deck;
  final String topic;
  const Setup(this.store, {super.key, this.topic = 'Mixed', this.deck});
  @override
  State<Setup> createState() => _SetupState();
}

class _SetupState extends State<Setup> {
  late String topic = widget.topic;
  String region = 'World', mode = 'Classic';
  int length = 5;
  Widget options(
    String title,
    List<String> items,
    String selected,
    ValueChanged<String> change,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: label),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          children: [
            for (final option in items)
              ChoiceChip(
                backgroundColor: paper,
                selectedColor: pine,
                showCheckmark: false,
                labelStyle: TextStyle(
                  color: option == selected ? paper : pine,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
                label: Text(option),
                selected: option == selected,
                onSelected: (_) => setState(() => change(option)),
              ),
          ],
        ),
        gap,
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final atlas = widget.store.atlas;
    final private = widget.deck != null;
    final pool = private
        ? widget.store.state.cards
              .where((c) => c.deck == widget.deck)
              .map((c) => c.asClue(atlas))
              .toList()
        : atlas.filter(topic, region);
    final rounds = min(length, pool.length);
    return Scaffold(
      appBar: AppBar(title: Text(private ? 'Private game' : 'Practice')),
      body: PageBody([
        if (private) ...[
          Text(widget.deck!, style: heading),
          gap,
          const Text(
            'No scores or clues from private games go into the journal.',
            style: detail,
          ),
          space,
        ] else ...[
          options('SUBJECT', topics, topic, (t) => topic = t),
          options('REGION', regions, region, (r) => region = r),
        ],
        options(
          'ANSWERS',
          ['Classic', 'Expert', 'Typed'],
          mode,
          (m) => mode = m,
        ),
        Text(switch (mode) {
          'Classic' =>
            region == 'World'
                ? 'Four countries from two regions.'
                : 'Four countries from the selected region.',
          'Expert' => 'All four countries are in the same region.',
          _ => 'Type a country, then confirm your answer.',
        }, style: detail),
        space,
        if (pool.length > 5)
          options(
            'ROUNDS',
            ['5', '10'],
            length.toString(),
            (v) => length = int.parse(v),
          ),
        FilledButton(
          onPressed: rounds == 0
              ? null
              : () => play(
                  context,
                  widget.store,
                  Trip.play(
                    atlas,
                    topic: private ? 'Private' : topic,
                    region: region,
                    custom: private ? pool : null,
                    typed: mode == 'Typed',
                    expert: mode == 'Expert',
                    length: rounds,
                  ),
                ),
          child: Text(rounds == 1 ? 'Start 1 round' : 'Start $rounds rounds'),
        ),
        gap,
        Text(
          '${pool.length} available · ${rounds * 100} possible points',
          textAlign: TextAlign.center,
          style: detail,
        ),
      ]),
    );
  }
}

class PlayScreen extends StatefulWidget {
  final Store store;
  final Trip trip;
  const PlayScreen(this.store, this.trip, {super.key});
  @override
  State<PlayScreen> createState() => _PlayState();
}

class _PlayState extends State<PlayScreen> {
  late Trip trip = widget.trip;
  final input = TextEditingController();
  final scroll = ScrollController();
  bool summary = false,
      saving = false,
      failed = false,
      replay = false,
      leaving = false;
  @override
  void dispose() {
    input.dispose();
    scroll.dispose();
    super.dispose();
  }

  void top() {
    FocusScope.of(context).unfocus();
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  Future<void> leave() async {
    if (saving || leaving) return;
    leaving = true;
    final exit =
        summary ||
        await confirm(
          context,
          'End this trip?',
          trip.finished
              ? 'Your completed score will stay in the journal.'
              : 'This unfinished trip will be discarded.',
          'End trip',
        );
    if (mounted && exit) Navigator.pop(context);
    leaving = false;
  }

  void submit(Place? p) {
    if (trip.revealed || saving) return;
    top();
    setState(() => trip.submit(p));
    if (trip.finished) save();
  }

  Future<void> save() async {
    final before = widget.store.state;
    final next = before.record(trip, DateTime.now());
    if (identical(before, next)) {
      replay = trip.daily != null;
      return;
    }
    setState(() => saving = true);
    final ok = await widget.store.save(next);
    if (mounted)
      setState(() {
        saving = false;
        failed = !ok;
      });
  }

  void next() {
    top();
    input.clear();
    setState(() {
      if (trip.finished) {
        summary = true;
      } else {
        trip.advance();
      }
    });
  }

  void restart(bool misses) {
    top();
    input.clear();
    final selected = trip.answers
        .where((a) => !misses || !a.exact)
        .map((a) => a.card)
        .toList();
    setState(() {
      trip = Trip.play(
        widget.store.atlas,
        custom: misses || trip.local || trip.review ? selected : null,
        typed: trip.typed,
        topic: trip.topic,
        region: trip.region,
        expert: trip.expert,
        review: misses || trip.review,
        daily: misses ? null : trip.daily,
        length: selected.length,
      );
      summary = false;
      failed = false;
      replay = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final card = trip.current.card;
    return PopScope(
      canPop: summary,
      onPopInvokedWithResult: (didPop, _) async {
        if (!didPop) await leave();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'Close trip',
            icon: const Icon(Icons.close_rounded),
            onPressed: leave,
          ),
          title: Text(
            summary
                ? 'Trip complete'
                : trip.review
                ? 'Review'
                : trip.daily != null
                ? 'Daily journey'
                : trip.local
                ? 'Private game'
                : 'Practice',
          ),
          actions: [
            if (!summary)
              Padding(
                padding: const EdgeInsets.only(right: 18),
                child: Text(
                  '${trip.points} pts',
                  style: strong.copyWith(color: clay, fontSize: 16),
                ),
              ),
          ],
        ),
        body: PageBody(
          controller: scroll,
          summary
              ? summaryView()
              : [
                  Row(
                    children: [
                      for (int i = 0; i < trip.rounds.length; i++)
                        Expanded(
                          child: Container(
                            height: 6,
                            margin: const EdgeInsets.symmetric(horizontal: 2),
                            decoration: BoxDecoration(
                              borderRadius: small,
                              color: i < trip.answers.length
                                  ? (trip.answers[i].exact ? pine : clay)
                                  : i == trip.index
                                  ? gold
                                  : line,
                            ),
                          ),
                        ),
                    ],
                  ),
                  gap,
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'ROUND ${trip.index + 1} OF ${trip.rounds.length}',
                          style: label,
                        ),
                      ),
                      Text('${trip.correct} correct', style: detail),
                    ],
                  ),
                  gap,
                  if (!trip.revealed)
                    ...question(card)
                  else
                    ...reveal(trip.answers.last),
                ],
        ),
      ),
    );
  }

  List<Widget> question(Clue card) {
    final icon = switch (card.topic) {
      'Nature' => Icons.landscape_rounded,
      'Landmarks' => Icons.account_balance_rounded,
      'Culture' => Icons.local_florist_outlined,
      'Outlines' => Icons.map_outlined,
      _ => Icons.bookmark_outline,
    };
    return [
      Semantics(
        liveRegion: true,
        child: Panel(
          color: pine,
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(icon, size: 22, color: gold),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      card.topic.toUpperCase(),
                      style: label.copyWith(color: gold),
                    ),
                  ),
                ],
              ),
              gap,
              if (card.map) ...[OutlineView(card.place), gap],
              Text(
                card.prompt,
                style: heading.copyWith(
                  color: paper,
                  fontSize: card.map ? 22 : 23,
                  height: 1.24,
                  letterSpacing: -.4,
                ),
              ),
              if (trip.hinted) ...[
                gap,
                Text(
                  card.hint,
                  style: body.copyWith(
                    color: gold,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      Row(
        children: [
          Expanded(
            child: Text(
              trip.hinted ? 'Hint used · 75 pts' : 'Up to 100 pts',
              style: detail,
            ),
          ),
          if (!trip.hinted)
            TextButton.icon(
              onPressed: () => setState(trip.revealHint),
              icon: const Icon(Icons.lightbulb_outline_rounded, size: 19),
              label: const Text('Hint −25'),
            )
          else
            const SizedBox(height: 48),
        ],
      ),
      if (trip.typed)
        CountryField(
          widget.store.atlas,
          input,
          key: ValueKey(trip.index),
          submit: submit,
          title: 'Which country?',
        )
      else
        for (final (i, p) in trip.current.options.indexed) ...[
          Panel(
            padding: 10,
            tap: () => submit(p),
            Row(
              children: [
                Container(
                  width: 35,
                  height: 35,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    color: mist,
                    borderRadius: small,
                  ),
                  child: Text(
                    'ABCD'[i],
                    style: strong.copyWith(fontSize: 15, color: pine),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(p.name, style: strong.copyWith(fontSize: 17)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],
      TextButton(
        onPressed: () => submit(null),
        child: const Text('Skip this round'),
      ),
    ];
  }

  Widget source(Clue card) => ExpansionTile(
    tilePadding: EdgeInsets.zero,
    childrenPadding: const EdgeInsets.only(bottom: 16),
    title: Text(
      card.local
          ? 'Permission record'
          : card.map
          ? 'Map source'
          : 'Clue source',
      style: detail,
    ),
    children: [SelectableText(card.source, style: detail)],
  );
  List<Widget> reveal(Guess a) {
    final title = a.exact
        ? 'Correct!'
        : a.answer == null
        ? 'Skipped'
        : a.points > 0
        ? 'Close!'
        : 'Off course';
    return [
      Semantics(
        liveRegion: true,
        child: Panel(
          color: a.exact ? mist : blush,
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    a.exact ? Icons.check_circle : Icons.explore_rounded,
                    color: a.exact ? pine : clay,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text('$title  +${a.points} pts', style: strong),
                  ),
                ],
              ),
              gap,
              Text(a.card.place.name, style: heading.copyWith(fontSize: 32)),
              if (!a.exact && a.answer != null)
                Text(
                  'You chose ${a.answer!.name} · ~${a.km} km apart',
                  style: detail,
                ),
              gap,
              Text(a.card.note, style: body),
            ],
          ),
        ),
      ),
      gap,
      if (failed) ...[
        const Text('Score could not be saved.', style: detail),
        OutlinedButton(onPressed: save, child: const Text('Try saving again')),
        gap,
      ],
      FilledButton(
        onPressed: saving ? null : next,
        child: Text(trip.finished ? 'See results' : 'Next round'),
      ),
      space,
      Text(a.card.topic.toUpperCase(), style: label),
      gap,
      if (a.card.map)
        Panel(color: pine, OutlineView(a.card.place))
      else
        Text(a.card.prompt, style: body),
      if (trip.hinted) ...[gap, Text(a.card.hint, style: detail)],
      source(a.card),
    ];
  }

  List<Widget> summaryView() {
    final perfect = trip.correct == trip.rounds.length;
    return [
      Panel(
        color: pine,
        Column(
          children: [
            const Icon(Icons.workspace_premium_outlined, size: 46, color: gold),
            gap,
            Text(
              perfect
                  ? 'Perfect trip!'
                  : '${trip.correct} of ${trip.rounds.length} correct',
              style: strong.copyWith(color: paper),
            ),
            Text(
              '${trip.points} / ${trip.rounds.length * 100}',
              style: heading.copyWith(fontSize: 40, color: gold),
            ),
            gap,
            Text(
              failed
                  ? 'Score unsaved'
                  : replay
                  ? 'Replay · First score kept'
                  : trip.local || trip.review
                  ? 'Practice only · No score saved'
                  : 'Saved in your journal',
              textAlign: TextAlign.center,
              style: detail.copyWith(color: paper),
            ),
          ],
        ),
      ),
      gap,
      if (!perfect) ...[
        FilledButton(
          onPressed: () => restart(true),
          child: const Text('Retry missed clues'),
        ),
        gap,
      ],
      OutlinedButton(
        onPressed: () => restart(false),
        child: Text(trip.daily != null ? 'Replay daily' : 'Play again'),
      ),
      TextButton(
        onPressed: () =>
            Navigator.of(context).popUntil((route) => route.isFirst),
        child: const Text('Done'),
      ),
      gap,
      const Text('ROUTE REVIEW', style: label),
      for (final a in trip.answers)
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          leading: Icon(
            a.exact ? Icons.check_circle_outline : Icons.explore_outlined,
            color: a.exact ? pine : clay,
          ),
          title: Text(a.card.place.name, style: strong),
          subtitle: Text('${a.card.topic} · +${a.points} pts', style: detail),
          children: [
            if (!a.exact)
              Text(
                a.answer == null ? 'Skipped' : 'Your guess · ${a.answer!.name}',
                style: detail,
              ),
            gap,
            if (a.card.map)
              Panel(color: pine, OutlineView(a.card.place))
            else
              Text(a.card.prompt, style: strong),
            gap,
            Text(a.card.note, style: body),
            gap,
          ],
        ),
    ];
  }
}
