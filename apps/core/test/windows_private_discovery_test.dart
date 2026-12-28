import 'dart:async';
import 'dart:convert';

import 'package:core_app/data/github.dart';
import 'package:core_app/data/library.dart';
import 'package:core_app/data/windows_games.dart';
import 'package:core_app/domain/project.dart';
import 'package:core_app/platform/catalog_link.dart' show Item;
import 'package:core_app/platform/device.dart';
import 'package:core_app/ui/windows_install.dart';
import 'package:core_app/ui/desktop_filter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Host extends Device {
  _Host({this.access, this.windowsX64 = true});
  String? access;
  @override
  final bool windowsX64;
  @override
  bool get windows => true;
  @override
  bool get android => false;
  @override
  bool get linux => false;
  @override
  bool get secureStorage => false;
  @override
  Future<String?> readToken() async => access;
  @override
  Future<void> storeToken(String? token) async => access = token;
}

class _Installed extends WindowsGames {
  _Installed(super.library);
  String? launched;

  @override
  Future<String?> installed(Item item) async =>
      item == Item.gram ? '0.1.1' : '0.1.0';

  @override
  Future<void> launchLocal(Project p, String version) async {
    launched = '${p.id}-$version';
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final requests = <http.Request>[];
  late _Host host;
  late Future<http.Response> Function(http.Request) reply;
  Future<Library> open() async {
    final library = Library(
      preferences: await SharedPreferences.getInstance(),
      device: host,
      github: GitHub(
        client: MockClient((request) {
          requests.add(request);
          return reply(request);
        }),
      ),
    );
    addTearDown(library.dispose);
    await library.init();
    await Future<void>.delayed(Duration.zero);
    return library;
  }

  setUp(() {
    requests.clear();
    host = _Host(access: 'fixture');
    SharedPreferences.setMockInitialValues({});
    reply = (_) async => http.Response('', 404);
  });

  test(
    'Windows discovers the private game before a hidden card can be opened',
    () async {
      SharedPreferences.setMockInitialValues({
        'refresh.attempt.v1.gram': DateTime.now().millisecondsSinceEpoch,
        'cache.v1.gram': jsonEncode({
          'releases': [
            {'tag_name': 'older', 'prerelease': false, 'assets': []},
          ],
        }),
      });
      final pending = Completer<http.Response>();
      reply = (_) => pending.future;
      final library = await open();
      final game = library.projects.singleWhere((p) => p.id == 'gram');
      final filter = DesktopFilter(library: library)
        ..group = CatalogGroup.games;
      final currents = library.projects.singleWhere(
        (p) => p.id == 'riverfold-currents',
      );
      expect(filter.accepts(currents, host), isTrue);
      expect(requests, hasLength(1));
      expect(
        requests.single.url.path,
        '/repos/${game.repository}/releases/tags/native-v0.1.1',
      );
      expect(requests.single.headers['authorization'], 'Bearer fixture');
      await library.refreshProject(game, force: true);
      expect(requests, hasLength(1));
      pending.complete(
        http.Response(
          jsonEncode({
            'tag_name': 'native-v0.1.1',
            'draft': false,
            'prerelease': true,
            'html_url': '${game.githubUrl}/releases/tag/native-v0.1.1',
            'assets': [
              {
                'name': 'Gram-0.1.1-Windows-x86_64.zip',
                'digest': 'sha256:${'0' * 64}',
              },
            ],
          }),
          200,
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(filter.accepts(game, host), isFalse);
      expect(library.states[game.id]!.loading, isFalse);
      expect(library.states[game.id]!.latest(false)?.tag, 'older');
    },
  );

  test(
    'signed-out Windows refresh and project details avoid private lookups',
    () async {
      host = _Host();
      final library = await open();
      final private = library.projects
          .where((p) => {'gram', 'riverfold-currents'}.contains(p.id))
          .toList();
      expect(private, hasLength(2));
      for (final p in private) {
        await library.refreshProject(p, force: true);
        await library.refreshCommits(p);
        await library.refreshBuilds(p);
      }
      expect(requests, isEmpty);
      library.projects = private;
      reply = (r) async => r.url.path.endsWith('/actions/runs')
          ? http.Response('{"workflow_runs":[]}', 200)
          : http.Response('[]', 200);
      await library.connect('fixture');
      expect(requests.any((r) => r.url.path.endsWith('/releases')), isTrue);
      expect(
        requests.every((r) => r.headers['authorization'] == 'Bearer fixture'),
        isTrue,
      );
      requests.clear();
      await library.connect(null);
      await open();
      expect(requests, isEmpty);
    },
  );

  testWidgets('signed-out offline games retain Launch under Supported', (
    t,
  ) async {
    host = _Host();
    final library = (await t.runAsync(open))!;
    final manager = _Installed(library);
    addTearDown(manager.dispose);
    final filter = DesktopFilter(library: library)..group = CatalogGroup.games;
    for (final id in ['gram', 'riverfold-currents']) {
      final game = library.projects.singleWhere((p) => p.id == id);
      expect(filter.accepts(game, host), isFalse);
      filter.installedWindows.add(id);
      expect(filter.accepts(game, host), isTrue);
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: WindowsInstall(
              key: ValueKey(id),
              project: game,
              library: library,
              dev: true,
              manager: manager,
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Install for Windows'), findsNothing);
      await t.tap(find.text('Launch'));
      await t.pumpAndSettle();
      expect(
        manager.launched,
        id == 'gram' ? 'gram-0.1.1' : 'riverfold-currents-0.1.0',
      );
    }
    expect(requests, isEmpty);
  });

  test('non-x64 Windows does not probe the private game', () async {
    host = _Host(access: 'fixture', windowsX64: false);
    await open();
    expect(requests, isEmpty);
  });
}
