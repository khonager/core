import 'package:core_app/data/game_catalog.dart';
import 'package:core_app/data/github.dart';
import 'package:core_app/data/library.dart';
import 'package:core_app/main.dart';
import 'package:core_app/platform/device.dart';
import 'package:core_app/ui/library_screen.dart';
import 'package:core_app/ui/desktop_filter.dart';
import 'package:core_app/ui/windows_install.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Windows extends Device {
  @override
  bool get windows => true;
  @override
  bool get windowsX64 => true;
  @override
  bool get android => false;
  @override
  bool get linux => false;
  @override
  bool get secureStorage => false;
}

void main() {
  testWidgets(
    'Windows Games opens public desktop offers offline and remembers Stable',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(1280, 900);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      SharedPreferences.setMockInitialValues({});
      Future<void> tap(Finder finder) async {
        await t.ensureVisible(finder);
        await t.pumpAndSettle();
        await t.tap(finder);
        await t.pumpAndSettle();
      }

      final requests = <http.BaseRequest>[];
      Future<Library> open() async {
        final library = (await t.runAsync(() async {
          final prefs = await SharedPreferences.getInstance();
          await prefs.reload();
          final client = MockClient((r) async {
            requests.add(r);
            return http.Response('', 503);
          });
          final feed = await rootBundle.loadString('assets/games-v1.json');
          final extra = await rootBundle.loadString('assets/extra-v1.json');
          final gram = await rootBundle.loadString('assets/gram-v1.json');
          final lib = Library(
            preferences: prefs,
            github: GitHub(client: client),
            device: _Windows(),
            gameCatalog: GameCatalog(prefs, client, feed),
            extraGames: GameCatalog.extra(prefs, client, extra),
            gramGames: GameCatalog.gram(prefs, client, gram),
          );
          await lib.init();
          return lib;
        }))!;
        addTearDown(library.dispose);
        expect(library.github.connected, isFalse);
        await t.pumpWidget(CoreApp(library: library));
        await t.pumpAndSettle();
        expect(
          t.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
          isTrue,
        );
        await tap(find.widgetWithText(ChoiceChip, 'Games'));
        return library;
      }

      Future<void> select(
        Library library,
        String id, {
        bool dev = true,
        String? pinned,
      }) async {
        final search = find.byType(TextField).first;
        await t.ensureVisible(search);
        await t.enterText(
          search,
          library.projects.singleWhere((p) => p.id == id).name,
        );
        await t.pumpAndSettle();
        final row = find.byWidgetPredicate(
          (w) => w is AppRow && w.project.id == id,
        );
        expect(row, findsOneWidget);
        await tap(row);
        final detail = t.widget<WindowsInstall>(find.byType(WindowsInstall));
        expect(detail.project.id, id);
        expect(detail.dev, dev);
        expect(find.textContaining('APK'), findsNothing);
        expect(
          find.text('Install for Windows'),
          dev || id == 'odd-shift' ? findsOneWidget : findsNothing,
        );
        final version =
            pinned ??
            library
                .gameFeedFor(id)!
                .current
                .windowsInstallers
                .lastWhere((r) => r.game == id)
                .version;
        expect(
          dev || id == 'odd-shift'
              ? find.textContaining('Windows x64 · $version')
              : find.text('Select Development for Windows x64 · $version.'),
          findsOneWidget,
        );
      }

      final first = await open();
      final games = DesktopFilter(library: first)..group = CatalogGroup.games;
      final visible = first.projects
          .where((p) => games.accepts(p, first.device))
          .map((p) => p.id);
      expect(visible.toSet(), {
        'elemental',
        'shadow-strike-arena',
        'glowferry',
        'odd-shift',
        'pocket-parade',
        'gram',
      });
      await select(first, 'gram');
      // The optional Library sign-in control remains available. Gram's own
      // installer must offer the reviewed build without any login prompt.
      expect(
        find.descendant(
          of: find.byType(WindowsInstall),
          matching: find.textContaining('Connect GitHub'),
        ),
        findsNothing,
      );
      expect(find.textContaining('private release'), findsNothing);
      expect(
        requests.any((r) => r.url.path.contains('/khonager/gram/')),
        isFalse,
      );
      expect(requests.every((r) => r.headers['authorization'] == null), isTrue);
      await tap(find.text('Stable'));
      expect(find.text('Install for Windows'), findsNothing);
      await select(first, 'pocket-parade', pinned: '0.1.0');
      await select(first, 'glowferry');
      await select(first, 'odd-shift', dev: false, pinned: '1.6.0');
      await tap(find.text('Development'));
      expect(find.textContaining('Windows x64 · 1.7.0-dev.1'), findsOneWidget);
      expect(find.text('Install for Windows'), findsOneWidget);
      await tap(find.text('Stable'));
      expect(find.textContaining('Windows x64 · 1.6.0'), findsOneWidget);
      await select(first, 'elemental');
      await select(first, 'shadow-strike-arena', pinned: '0.6.16');
      expect(find.textContaining('Cheetah (Experimental)'), findsOneWidget);
      await tap(find.text('Stable'));
      await t.pumpWidget(const SizedBox.shrink());
      await t.pumpAndSettle();

      final second = await open();
      await select(second, 'shadow-strike-arena', dev: false);
      expect(find.textContaining('Cheetah (Experimental)'), findsNothing);
      await select(second, 'elemental');
      await select(second, 'gram', dev: false);
    },
  );
}
