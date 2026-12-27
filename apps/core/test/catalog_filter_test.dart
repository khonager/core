import 'dart:io';
import 'package:core_app/data/core_updater.dart';
import 'package:core_app/data/library.dart';
import 'package:core_app/domain/project.dart';
import 'package:core_app/platform/linux_store.dart';
import 'package:core_app/ui/desktop_filter.dart';
import 'package:core_app/data/game_catalog.dart';
import 'package:core_app/data/github.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:core_app/ui/details_screen.dart';
import 'package:core_app/ui/library_screen.dart';
import 'package:core_app/ui/linux_home.dart';
import 'package:core_app/ui/theme.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'widget_test.dart' show library, TestDevice, AndroidTestDevice;

class _Host extends TestDevice {
  _Host([TargetPlatform platform = TargetPlatform.windows]) {
    overrideHost = platform;
  }
  @override
  bool get linux => overrideHost == TargetPlatform.linux;
  @override
  bool get secureStorage => false;
}

class _Offline extends LinuxStore {
  _Offline() : super(dataHome: Directory.systemTemp.path);
  int plays = 0;
  @override
  Future<Map<String, dynamic>?> localEntry(String id) async => id == 'odd-shift'
      ? {'version': '1.5.0', 'dev': false, 'digest': 'sha256:${'0' * 64}'}
      : null;
  @override
  Future<bool> running(String id) async => false;
  @override
  Future<int> launch(String id, String executable) async {
    expect(id, 'odd-shift');
    plays++;
    return 0;
  }
}

class _Updater extends CoreUpdater {
  _Updater() : super(cache: Directory.systemTemp);
  @override
  Future<void> start() async {}
}

Future<Library> _fixture(
  WidgetTester t,
  TestDevice device,
  Set<String> ids,
) async {
  t.view.physicalSize = const Size(1280, 1180);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  final lib = (await t.runAsync(() => library(device: device, offline: true)))!;
  addTearDown(lib.dispose);
  lib.projects = [
    for (final p in lib.projects)
      if (ids.contains(p.id)) p,
  ];
  return lib;
}

Future<void> _show(WidgetTester t, Widget child) async {
  await t.pumpWidget(MaterialApp(theme: coreTheme(), home: child));
  await t.pumpAndSettle();
}

const supported = 'Supported on this device';
bool enabled(WidgetTester t) =>
    t.widget<SwitchListTile>(find.byType(SwitchListTile)).value;
Set<String> rows(WidgetTester t) => {
  for (final row in t.widgetList<AppRow>(find.byType(AppRow))) row.project.id,
};
Future<void> tap(WidgetTester t, String label) async {
  final item = find.text(label).first;
  await t.ensureVisible(item);
  await t.pumpAndSettle();
  await t.tap(item);
  await t.pumpAndSettle();
}

void main() {
  test('websites have a safe, absolute HTTP(S) route', () {
    Project site(String url) => Project(
      id: 'site',
      name: 'Site',
      description: '',
      repository: 'owner/site',
      website: url,
    );
    for (final bad in [
      'javascript:alert(1)',
      'file:///home',
      'https:relative',
      'https:///path',
      'https://user:pass@example.org',
      'https://bad host',
      'https://host:99999',
      'https://host\\bad',
      '//example.org',
    ]) {
      expect(site(bad).safeWebsite, isNull, reason: bad);
      expect(
        (DesktopFilter()..group = CatalogGroup.websites).accepts(
          site(bad),
          _Host(),
        ),
        isFalse,
      );
    }
    for (final url in [
      'https://example.org/app?q=1',
      'http://example.org:8080/',
    ]) {
      expect(site(url).safeWebsite, url);
    }
  });

  testWidgets(
    'Windows combines category, support and search without an APK fallback',
    (t) async {
      final device = _Host();
      final lib = await _fixture(t, device, {
        'tipstroke',
        'odd-shift',
        'trace',
        'gram',
        'trans',
        'website',
      });
      lib.states['trace']!.releases = [
        Release({
          'tag_name': 'v9.0.0',
          'html_url': 'https://github.com/example/app/releases/tag/v9.0.0',
          'assets': [
            {'name': 'app-universal.apk'},
          ],
        }),
      ];
      await _show(t, LibraryScreen(library: lib));
      expect(enabled(t), isTrue);
      expect(rows(t), {'tipstroke', 'odd-shift', 'trans', 'website'});
      await tap(t, 'Games');
      expect(rows(t), {'odd-shift'});
      await tap(t, supported);
      expect(rows(t), {'odd-shift', 'gram'});
      await tap(t, 'Apps');
      expect(rows(t), {'tipstroke', 'trace', 'trans'});
      await tap(t, 'Trace');
      expect(find.byType(DetailsScreen), findsOneWidget);
      expect(find.textContaining('APK'), findsNothing);
      await tap(t, supported);
      expect(find.byType(DetailsScreen), findsNothing);
      expect(rows(t), {'tipstroke'});
      await tap(t, 'All');
      expect(enabled(t), isTrue);
      expect(rows(t), contains('odd-shift'));
      await tap(t, 'Websites');
      expect(rows(t), {'trans', 'website'});
      await t.enterText(find.byType(TextField), 'tran');
      await t.pumpAndSettle();
      expect(rows(t), {'trans'});
      await tap(t, 'Trans');
      await tap(t, 'Open website');
      expect(device.openedUrls, ['https://trans.khonager.de']);
    },
  );

  testWidgets('unknown host starts unfiltered with all categories available', (
    t,
  ) async {
    final lib = await _fixture(t, _Host(TargetPlatform.fuchsia), {
      'trace',
      'tipstroke',
      'odd-shift',
      'trans',
    });
    await _show(t, LibraryScreen(library: lib));
    expect(find.text(supported), findsNothing);
    expect(rows(t), {'trace', 'tipstroke', 'odd-shift', 'trans'});
    await tap(t, 'Websites');
    expect(rows(t), {'trans'});
    await tap(t, 'Games');
    expect(rows(t), {'odd-shift'});
    await tap(t, 'All');
    expect(rows(t), {'trace', 'tipstroke', 'odd-shift', 'trans'});
  });

  testWidgets(
    'Windows ARM and unapproved Windows pins never advertise a native install',
    (t) async {
      final device = _Host()..x64 = false;
      final lib = await _fixture(t, device, {
        'odd-shift',
        'tipstroke',
        'trans',
      });
      await _show(t, LibraryScreen(library: lib));
      expect(rows(t), {'trans'});
      device.x64 = true;
      lib.projects
              .singleWhere((p) => p.id == 'odd-shift')
              .gameDelivery!['windowsX64']['size'] =
          0;
      lib.changed();
      await t.pumpAndSettle();
      expect(rows(t), {'trans', 'tipstroke'});
    },
  );

  testWidgets(
    'Windows requires a verified app feed for an otherwise managed ID',
    (t) async {
      final empty = await _fixture(t, _Host(), {'unai'});
      final app = empty.projects.single;
      await _show(t, LibraryScreen(library: empty));
      expect(rows(t), isEmpty);
      await t.pumpWidget(const SizedBox.shrink());
      final client = MockClient((request) async => http.Response('', 503));
      final catalog = WindowsCatalog(
        empty.preferences,
        client,
        File('assets/windows-v1.json').readAsStringSync(),
      );
      final ready = Library(
        preferences: empty.preferences,
        device: _Host(),
        github: GitHub(client: client),
        windowsCatalog: catalog,
      )..projects = [app];
      ready.states[app.id] = ProjectState();
      addTearDown(ready.dispose);
      await _show(t, LibraryScreen(library: ready));
      await tap(t, 'Apps');
      expect(rows(t), {'unai'});
      await tap(t, 'Games');
      expect(rows(t), isEmpty);
    },
  );

  testWidgets(
    'compact desktop hides unsafe website actions even when showing all titles',
    (t) async {
      final device = _Host();
      final lib = await _fixture(t, device, {'trace'});
      t.view.physicalSize = const Size(390, 844);
      lib.projects = const [
        Project(
          id: 'trace',
          name: 'No link',
          description: 'Fixture',
          repository: 'example/app',
          website: 'https://owner:pass@example.org/',
        ),
      ];
      await _show(t, LibraryScreen(library: lib));
      expect(rows(t), isEmpty);
      await tap(t, supported);
      await tap(t, 'No link');
      expect(find.byType(DetailsScreen), findsOneWidget);
      expect(find.text('Open website'), findsNothing);
      expect(device.openedUrls, isEmpty);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'Android keeps the mobile library while checking compatible APKs independently',
    (t) async {
      final lib = await _fixture(t, AndroidTestDevice(), {
        'trace',
        'tipstroke',
      });
      final p = lib.projects.firstWhere((p) => p.id == 'trace');
      final release = Release({
        'tag_name': 'v1.2.3',
        'assets': [
          {'name': 'Windows.zip'},
          {'name': 'app-x86_64.apk'},
        ],
      });
      lib.states[p.id]!.releases = [release];
      expect(lib.compatibleReleases(p, false).isNotEmpty, isFalse);
      release.json['assets'] = [
        {'name': 'app-arm64-v8a.apk'},
      ];
      expect(lib.compatibleReleases(p, false).isNotEmpty, isTrue);
      await _show(t, LibraryScreen(library: lib));
      expect(find.byType(CatalogFilters), findsNothing);
      expect(rows(t), {'trace', 'tipstroke'});
    },
  );

  testWidgets(
    'Linux retains controller focus, offline Play and website actions across filters',
    (t) async {
      final deck = _Host(TargetPlatform.linux);
      final lib = await _fixture(t, deck, {
        'odd-shift',
        'trans',
        'trace',
        'originguessr',
      });
      final store = _Offline();
      final odd = lib.projects.singleWhere((p) => p.id == 'odd-shift');
      const unavailable = Project(
        id: 'missing',
        name: 'Unconfirmed',
        description: 'No matching archive',
        category: 'Games',
        repository: 'owner/missing',
        linuxX64: {
          'schema': 1,
          'asset': 'game-{version}.tar.gz',
          'private': false,
          'files': <String>[],
          'executable': 'game',
        },
      );
      await _show(
        t,
        GameLibrary(
          library: lib,
          projects: [odd, unavailable],
          store: store,
          updater: _Updater(),
          offline: Directory('no-offline-build'),
        ),
      );
      expect(enabled(t), isTrue);
      expect(find.text('Unconfirmed'), findsNothing);
      expect(find.text('Play'), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await t.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'Game 0');
      await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await t.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'Game action');
      // Exercise the same focus traversal that the shoulder buttons and A use.
      for (var i = 0; i < 25; i++) {
        final node = FocusManager.instance.primaryFocus?.context;
        if (node != null &&
            find
                .ancestor(
                  of: find.byWidget(node.widget),
                  matching: find.widgetWithText(ChoiceChip, 'Websites'),
                )
                .evaluate()
                .isNotEmpty) {
          break;
        }
        await t.sendKeyEvent(LogicalKeyboardKey.tab);
        await t.pumpAndSettle();
      }
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(
        t
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Websites'))
            .selected,
        isTrue,
      );
      expect(find.text('Play'), findsNothing);
      await tap(t, 'Trans · Website');
      await tap(t, 'Open website');
      expect(deck.openedUrls, ['https://trans.khonager.de']);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      await tap(t, 'Games');
      expect(find.text('Play'), findsOneWidget);
      await tap(t, supported);
      expect(find.text('Unconfirmed'), findsOneWidget);
      expect(find.textContaining('OriginGuessr ·'), findsOneWidget);
      await tap(t, supported);
      expect(find.text('Unconfirmed'), findsNothing);
      await tap(t, 'Play');
      expect(store.plays, 1);
      expect(find.textContaining('APK'), findsNothing);
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );
}
