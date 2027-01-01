import 'dart:async';

import 'package:core_app/data/library.dart';
import 'package:core_app/data/linux_download.dart' show LinuxBuild;
import 'package:core_app/data/windows_games.dart';
import 'package:core_app/domain/project.dart';
import 'package:core_app/platform/catalog_link.dart' show Item;
import 'package:core_app/ui/windows_install.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _eos = Project(
  id: 'elemental',
  name: 'Element of Survival',
  description: 'Fixture',
  repository: 'khonager/core',
);

class _Catalog extends Fake implements Library {
  @override
  Never? get gameCatalog => null;
  @override
  Never? get updates => null;
  @override
  Never? get windowsCatalog => null;
}

class _Games extends WindowsGames {
  @override
  bool get supportsManagedRemoval => false;
  _Games(this.version) : super(_Catalog());
  String? version;
  final actions = <String>[];
  Completer<void>? _pending;

  @override
  Future<String?> installed(Item item) async => version;
  @override
  bool get busy => _pending != null;
  @override
  Future<void> installLocal(Project project, {LinuxBuild? approved}) async {
    expect(approved?.version, '0.31.0');
    actions.add('install:${project.id}');
    if (version == null) {
      final pending = _pending = Completer<void>();
      notifyListeners();
      await pending.future;
    } else {
      version = WindowsGames.offer(project, true)!.version;
    }
  }

  @override
  void cancel() {
    if (!busy) return;
    actions.add('cancel');
    _pending!.complete();
    _pending = null;
    notifyListeners();
  }

  @override
  Future<void> launchLocal(Project project, String version) async {
    actions.add('launch:${project.id}:$version');
  }
}

Future<void> _show(WidgetTester t, _Games games, {bool dev = true}) async {
  addTearDown(games.dispose);
  final body = WindowsInstall(
    library: games.library,
    manager: games,
    project: _eos,
    dev: dev,
  );
  await t.pumpWidget(MaterialApp(home: Scaffold(body: body)));
  await t.pumpAndSettle();
  expect(
    find.textContaining(RegExp('Android|APK|Linux|macOS|TestFlight')),
    findsNothing,
  );
}

void main() {
  testWidgets('unsigned Windows install can be cancelled', (t) async {
    final games = _Games(null);
    await _show(t, games);
    expect(find.textContaining('Unsigned preview'), findsOneWidget);
    expect(find.text('Launch'), findsNothing);
    await t.tap(find.text('Install for Windows'));
    await t.pump();
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(games.actions, ['install:elemental', 'cancel']);
    expect(find.text('Install for Windows'), findsOneWidget);
  });

  testWidgets('Windows update waits for explicit Launch', (t) async {
    final games = _Games('0.30.0');
    await _show(t, games);
    await t.tap(find.text('Update for Windows'));
    await t.pumpAndSettle();
    expect(games.actions, ['install:elemental']);
    expect(find.text('Update for Windows'), findsNothing);
    await t.tap(find.text('Launch'));
    await t.pumpAndSettle();
    expect(games.actions.last, 'launch:elemental:0.31.0');
  });

  testWidgets('installed Windows game can launch without a live catalog', (
    t,
  ) async {
    final games = _Games('0.31.0');
    await _show(t, games);
    expect(find.text('Install for Windows'), findsNothing);
    expect(find.text('Update for Windows'), findsNothing);
    await t.tap(find.text('Launch'));
    await t.pumpAndSettle();
    expect(games.actions, ['launch:elemental:0.31.0']);
  });

  testWidgets('unavailable channel cannot install an EOS build', (t) async {
    await _show(t, _Games(null), dev: false);
    expect(
      find.textContaining('Select Development for Windows x64'),
      findsOneWidget,
    );
    expect(find.text('Install for Windows'), findsNothing);
  });
}
