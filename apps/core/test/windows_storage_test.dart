import 'dart:async';

import 'package:core_app/data/library.dart';
import 'package:core_app/data/windows_games.dart';
import 'package:core_app/domain/project.dart';
import 'package:core_app/platform/catalog_link.dart' show Item;
import 'package:core_app/ui/theme.dart';
import 'package:core_app/ui/windows_install.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const tip = Project(
  id: 'tipstroke',
  name: 'TipStroke',
  description: '',
  repository: 'khonager/TipStroke',
);
const odd = Project(
  id: 'odd-shift',
  name: 'Odd Shift',
  description: '',
  repository: 'khonager/core',
);
const absent = Project(
  id: 'elemental',
  name: 'Absent',
  description: '',
  repository: 'khonager/core',
);
const here = r'C:\Profile';
const there = r'D:\New library';

class _Catalog extends Fake implements Library {
  @override
  List<Project> projects = [tip, odd, absent];
  @override
  Never? get windowsCatalog => null;
  @override
  Never? get gameCatalog => null;
}

class _Games extends WindowsGames {
  @override
  bool get supportsManagedRemoval => false;
  _Games() : super(_Catalog());
  final List<String> actions = [];
  final versions = {Item.tipstroke: '0.1.3-dev.220715342', Item.odd: '1.6.0'};
  String? picked = there;
  String destination = here;
  bool held = false;
  bool running = false;
  final latch = Completer<void>();
  @override
  Future<String?> installed(Item item) async => versions[item];
  @override
  String get defaultLocation => destination;
  @override
  String location(Item item, String version) =>
      '$here\\CoreManagedGames\\${item.name}-$version';
  @override
  Future<String?> pickLocation() async => picked;
  @override
  Future<void> openFolder(Item item) async => actions.add('open ${item.name}');
  @override
  Future<void> setDefaultLocation(String? path) async {
    actions.add('default $path');
    destination = path ?? here;
  }

  @override
  void cancel() {
    if (held && !latch.isCompleted) latch.complete();
  }

  @override
  Future<String> moveInstallation(
    Item item,
    String folder,
    String expectedVersion,
  ) async {
    actions.add('move ${item.name} $expectedVersion $folder');
    if (held) {
      await latch.future;
      throw const WindowsMoveFailure('Cancelled.');
    }
    if (running && item == Item.tipstroke) {
      throw const WindowsMoveFailure('Close the running app.');
    }
    return 'Moved ${item.name}.';
  }
}

Future<_Games> _open(WidgetTester t, {bool single = false}) async {
  final g = _Games();
  addTearDown(g.dispose);
  await t.pumpWidget(
    MaterialApp(
      theme: coreTheme(),
      home: Scaffold(
        body: Builder(
          builder: (context) => single
              ? WindowsInstall(
                  project: tip,
                  library: g.library,
                  dev: true,
                  manager: g,
                )
              : TextButton(
                  onPressed: () =>
                      showInstallationFolders(context, g.library, manager: g),
                  child: const Text('Folders'),
                ),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
  if (!single) await tap(t, 'Folders');
  return g;
}

Future<void> tap(WidgetTester t, String label) async {
  final node = find.text(label);
  await t.ensureVisible(node);
  await t.pumpAndSettle();
  await t.tap(node);
  await t.pumpAndSettle();
}

void main() {
  testWidgets(
    'Explorer and confirmed individual move use the installed item and version',
    (t) async {
      final g = await _open(t, single: true);
      await tap(t, 'Open installation folder');
      await tap(t, 'Move installation');
      await tap(t, 'Choose folder');
      expect(find.text(r'D:\New library\CoreManagedGames'), findsOneWidget);
      expect(find.text('TipStroke · 0.1.3-dev.220715342'), findsOneWidget);
      expect(g.actions, ['open tipstroke']);
      await tap(t, 'Move');
      expect(g.actions, [
        'open tipstroke',
        'move tipstroke 0.1.3-dev.220715342 $there',
      ]);
      expect(find.text('Moved tipstroke.'), findsOneWidget);
      await tap(t, 'Close');
      expect(find.text('Open installation folder'), findsOneWidget);
    },
  );
  testWidgets(
    'Cancelled picker or changed version does not move an installation',
    (t) async {
      final g = await _open(t, single: true);
      g.picked = null;
      await tap(t, 'Move installation');
      await tap(t, 'Choose folder');
      expect(find.text('Move'), findsNothing);
      g.picked = there;
      g.versions[Item.tipstroke] = '0.1.4';
      await tap(t, 'Choose folder');
      expect(find.textContaining('TipStroke changed.'), findsOneWidget);
      expect(find.text('Move'), findsNothing);
      expect(g.actions, isEmpty);
    },
  );
  testWidgets(
    'Changing or resetting the default requires approval and never moves apps',
    (t) async {
      final g = await _open(t);
      await tap(t, 'Change default');
      expect(g.actions, isEmpty);
      await tap(t, 'Save default');
      expect(g.actions, ['default $there']);
      expect(find.text(r'D:\New library\CoreManagedGames'), findsOneWidget);
      await tap(t, 'Restore default');
      expect(g.actions, hasLength(1));
      await tap(t, 'Save default');
      expect(g.actions, ['default $there', 'default null']);
    },
  );
  testWidgets(
    'Batch shows blocked item and continues only verified installations',
    (t) async {
      final g = await _open(t);
      g.running = true;
      await tap(t, 'Move all');
      expect(g.actions, isEmpty);
      expect(find.textContaining('Absent'), findsNothing);
      await tap(t, 'Move all (2)');
      expect(g.actions, [
        'move tipstroke 0.1.3-dev.220715342 $there',
        'move odd 1.6.0 $there',
      ]);
      expect(find.text('Close the running app.'), findsOneWidget);
      expect(find.text('Moved odd.'), findsOneWidget);
    },
  );
  testWidgets('Cancel stops the current move and skips waiting work', (
    t,
  ) async {
    final g = await _open(t);
    g.held = true;
    await tap(t, 'Move all');
    await t.tap(find.text('Move all (2)'));
    await t.pump();
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(g.actions, ['move tipstroke 0.1.3-dev.220715342 $there']);
    expect(find.text('Cancelled.'), findsOneWidget);
    expect(find.text('Skipped after cancellation.'), findsOneWidget);
  });
}
