import 'material.dart';

import 'design.dart';
import 'game.dart';
import 'journal.dart';
import 'play.dart';

const privacy =
    'Use place clues only. Leave out names, photos, personal locations and ancestry. Save contributions only with voluntary permission.';

class DeckShelf extends StatefulWidget {
  final Store store;
  const DeckShelf(this.store, {super.key});
  @override
  State<DeckShelf> createState() => _DeckShelfState();
}

class _DeckShelfState extends State<DeckShelf> {
  Store get store => widget.store;
  Future<void> add([String? deck]) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => Editor(store, deck)),
    );
    if (mounted) setState(() {});
  }

  Future<void> remove(String deck, [Contribution? card]) async {
    if (!await confirm(
      context,
      card == null ? 'Delete this deck?' : 'Delete this clue?',
      card == null
          ? 'All clues and permission records in “$deck” will be deleted from this device.'
          : 'This removes the clue and its permission record from this device.',
      'Delete',
    ))
      return;
    final keep = store.state.cards
        .where((c) => card == null ? c.deck != deck : c != card)
        .toList();
    final saved = await store.save(store.state.withCards(keep));
    if (!mounted) return;
    if (saved) {
      setState(() {});
    } else {
      notice(context, 'Could not save this change.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final decks = <String, List<Contribution>>{};
    for (final c in store.state.cards) {
      (decks[c.deck] ??= []).add(c);
    }
    return PageBody([
      const Text('My decks', style: heading),
      gap,
      const Text(
        'Write a place clue and choose its answer. A single card is enough to start playing.',
        style: body,
      ),
      gap,
      FilledButton.icon(
        onPressed: () => add(),
        icon: const Icon(Icons.add),
        label: const Text('New deck'),
      ),
      space,
      for (final entry in decks.entries) ...[
        Panel(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: Text(entry.key, style: strong)),
                  IconButton(
                    tooltip: 'Delete deck',
                    onPressed: () => remove(entry.key),
                    icon: const Icon(Icons.delete_outline_rounded, color: clay),
                  ),
                ],
              ),
              Text(
                '${entry.value.length} ${entry.value.length == 1 ? "card" : "cards"}',
                style: detail,
              ),
              gap,
              FilledButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => Setup(store, deck: entry.key),
                  ),
                ),
                child: const Text('Play deck'),
              ),
              TextButton.icon(
                onPressed: () => add(entry.key),
                icon: const Icon(Icons.add),
                label: const Text('Add a clue'),
              ),
              ExpansionTile(
                title: const Text('Manage cards'),
                tilePadding: EdgeInsets.zero,
                children: [
                  for (final card in entry.value)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(card.country, style: strong),
                        Text(card.clue, style: body),
                        Text(
                          '${card.kind} · Permission recorded ${card.date}\n${card.source}',
                          style: detail,
                        ),
                        TextButton(
                          onPressed: () => remove(entry.key, card),
                          child: const Text('Delete clue'),
                        ),
                        gap,
                      ],
                    ),
                ],
              ),
            ],
          ),
        ),
        gap,
      ],
      const Panel(
        color: mist,
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.lock_outline_rounded, color: pine),
            gap,
            Text('Only on this device', style: strong),
            Text(privacy, style: body),
            gap,
            Text(
              'No uploads or automatic backups. Delete a card if permission is withdrawn. Anyone with access to this app can read its decks.',
              style: detail,
            ),
          ],
        ),
      ),
    ]);
  }
}

class Editor extends StatefulWidget {
  final Store store;
  final String? deck;
  const Editor(this.store, this.deck, {super.key});
  @override
  State<Editor> createState() => _EditorState();
}

class _EditorState extends State<Editor> {
  late final deck = TextEditingController(text: widget.deck);
  final country = TextEditingController(),
      clue = TextEditingController(),
      source = TextEditingController();
  String kind = provenance.first;
  String? error;
  bool allowed = false, saving = false;
  @override
  void dispose() {
    for (final t in [deck, country, clue, source]) {
      t.dispose();
    }
    super.dispose();
  }

  Future<void> save() async {
    if (saving) return;
    final store = widget.store;
    final card = Contribution(
      deck: deck.text.trim(),
      country: store.atlas.resolve(country.text)?.name ?? '',
      clue: clue.text.trim(),
      source: source.text.trim(),
      kind: kind,
      date: dayKey(DateTime.now()),
      permission: allowed,
    );
    final problem = card.validate(store.atlas);
    if (problem != null) {
      setState(() => error = problem);
      return;
    }
    if (widget.deck == null &&
        store.state.cards.any(
          (c) => c.deck.toLowerCase() == card.deck.toLowerCase(),
        )) {
      setState(() => error = 'This deck exists. Use Add a clue in that deck.');
      return;
    }
    setState(() => saving = true);
    final ok = await store.save(
      store.state.withCards([...store.state.cards, card]),
    );
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context);
    } else {
      setState(() {
        saving = false;
        error = 'Could not save this clue.';
      });
    }
  }

  Widget field(
    TextEditingController t,
    String title,
    int max, {
    int lines = 1,
  }) => TextField(
    autocorrect: false,
    enableSuggestions: false,
    enableIMEPersonalizedLearning: false,
    controller: t,
    maxLength: max,
    maxLines: lines,
    textCapitalization: TextCapitalization.sentences,
    decoration: InputDecoration(labelText: title),
  );
  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !saving,
    child: Scaffold(
      appBar: AppBar(
        title: Text(widget.deck == null ? 'New deck' : 'Add a clue'),
      ),
      body: PageBody([
        const Text(privacy, style: detail),
        gap,
        if (widget.deck == null)
          field(deck, 'Deck name', 32)
        else
          Text(widget.deck!, style: strong),
        gap,
        CountryField(widget.store.atlas, country, title: 'Answer country'),
        gap,
        field(clue, 'Clue about a place', 180, lines: 3),
        DropdownButtonFormField<String>(
          initialValue: kind,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Clue origin'),
          items: [
            for (final k in provenance)
              DropdownMenuItem(value: k, child: Text(k)),
          ],
          onChanged: (v) => setState(() {
            kind = v!;
            allowed = false;
          }),
        ),
        gap,
        field(source, 'Source or context', 100, lines: 2),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: allowed,
          onChanged: (v) => setState(() => allowed = v ?? false),
          title: Text(
            kind == provenance.first
                ? 'I wrote this clue and agree to keep it on this device.'
                : 'The contributor freely chose to share this clue and allowed local play.',
          ),
        ),
        if (error != null)
          Semantics(
            liveRegion: true,
            child: Text(error!, style: body.copyWith(color: clay)),
          ),
        gap,
        FilledButton(
          onPressed: saving ? null : save,
          child: const Text('Save clue'),
        ),
      ]),
    ),
  );
}
