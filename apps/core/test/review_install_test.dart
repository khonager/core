import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:core_app/data/game_catalog.dart';
import 'package:core_app/data/github.dart';
import 'package:core_app/data/library.dart';
import 'package:core_app/data/linux_game.dart';
import 'package:core_app/platform/device.dart';
import 'package:core_app/platform/linux_store.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

const id = 'game-lake';
const label = 'Lake';
final seed = File('test/fixtures/games-revision-1.json').readAsStringSync();
const runnerHash =
    'b82e14a8372e07ac58abf333459175bbe2c156e2c66258390dcc7adb4900a535';
const root = '$id-Linux';
const exe = '$root/$id.x86_64';
const pack = '$root/$id.pck';
final runner = File(
  Platform.environment['REVIEW_PUBLIC_RUNNER'] ?? '../../runner/approved',
);
String digest(List<int> bytes) => 'sha256:${sha256.convert(bytes)}';
Map<String, dynamic> release(int v, List<int> bytes, {bool delta = false}) => {
  'id': id,
  'title': label,
  'version': '$v.0.0',
  'tag': '$id-$v.0.0',
  'sha': 'c' * 40,
  'assets': [
    {
      'name': '$id-$v.0.0-Linux-x86_64.tar.gz',
      'size': bytes.length,
      'id': v * 10,
      'digest': digest(bytes),
    },
    if (delta) ...[
      {
        'name': '$id.delta.json',
        'id': v * 10 + 1,
        'size': 4,
        'digest': digest([1, 2, 3, 4]),
      },
      {
        'name': '$id-1.coredelta',
        'id': v * 10 + 2,
        'size': 4,
        'digest': digest([1, 2, 3, 5]),
      },
    ],
  ],
};
Future<LinuxGame> game(
  Directory home,
  LinuxStore store,
  int v,
  List<int> bytes,
  Future<void> Function(Uri uri) before, {
  bool delta = false,
}) async {
  final row = release(v, bytes, delta: delta);
  final data = jsonDecode(seed);
  data['revision'] += v;
  data['games'].add(row);
  final prefs = await SharedPreferences.getInstance();
  final client = MockClient((r) async {
    expect(r.followRedirects, false);
    expect(r.headers['Authorization'], isNull);
    expect(r.url.host, 'github.com');
    expect(
      r.url.path.startsWith('/khonager/core/releases/download/${row['tag']}/'),
      true,
    );
    await before(r.url);
    return http.Response.bytes(bytes, 200);
  });
  final cat = GameCatalog(prefs, client, jsonEncode(data));
  final lib = Library(
    preferences: prefs,
    device: Device(),
    github: GitHub(client: client),
    gameCatalog: cat,
  );
  addTearDown(lib.dispose);
  final g = LinuxGame(
    lib,
    cat.current.entries[id]!.newProject,
    store: store,
    cache: Directory('${home.path}/cache$v'),
  )..dev = true;
  addTearDown(g.dispose);
  await g.refreshLocal();
  expect(g.offer?.version, '$v.0.0');
  expect(g.canInstall, true);
  return g;
}

// Exercise transfer cancellation on hosts that cannot use Linux symlinks.
class _EmptyStore extends LinuxStore {
  _EmptyStore(Directory root) : super(dataHome: root.path);
  @override
  Future<Map<String, dynamic>?> localEntry(String id) async => null;
  @override
  Future<bool> running(String id) async => false;
}

void main() {
  late Directory tmp;
  late LinuxStore store;
  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('review-catalog-');
    store = LinuxStore.supported
        ? LinuxStore(dataHome: tmp.path)
        : _EmptyStore(tmp);
    addTearDown(() => tmp.delete(recursive: true));
    SharedPreferences.setMockInitialValues({});
  });
  Future<List<int>> archive(int v) async {
    final source = await Directory(
      '${tmp.path}/source/$root',
    ).create(recursive: true);
    final executable = File('${source.path}/$id.x86_64');
    if (!executable.existsSync()) {
      expect(
        (await sha256.bind(runner.openRead()).single).toString(),
        runnerHash,
      );
      await runner.copy(executable.path);
    }
    await File('${source.path}/$id.pck').writeAsString('GDPC$v');
    final result = await Process.run('tar', [
      '-czf',
      'v.tar.gz',
      root,
    ], workingDirectory: source.parent.path);
    expect(result.exitCode, 0);
    return File('${source.parent.path}/v.tar.gz').readAsBytes();
  }

  for (final installed in [false, true]) {
    test(
      'guard a reviewed ${installed ? 'base' : 'empty slot'} against a newer completed install',
      () async {
        if (installed) {
          final base = await game(
            tmp,
            store,
            1,
            await archive(1),
            (_) async {},
          );
          await base.install();
          expect(base.installed?['version'], '1.0.0', reason: base.problem);
        }
        final held = Completer<void>(), started = Completer<void>();
        final older = await game(tmp, store, 2, await archive(2), (uri) async {
          started.complete();
          await held.future;
        });
        final newer = await game(tmp, store, 3, await archive(3), (_) async {});
        final first = older.install();
        await started.future.timeout(const Duration(seconds: 5));
        await newer.install();
        final interim = (await store.localEntry(id))?['version'];
        held.complete();
        await first;
        final finalVersion = (await store.installed(id))?['version'];
        expect(interim, '3.0.0', reason: newer.problem);
        expect(
          finalVersion,
          interim,
          reason: 'Older full download finished last',
        );
      },
      timeout: const Timeout(Duration(minutes: 2)),
      skip: !LinuxStore.supported || !runner.existsSync(),
    );
  }
  test(
    'optional delta header timeout falls back or reports an error',
    () async {
      final attempts = <String>[];
      final g = await game(tmp, store, 2, [1, 2, 3], (uri) async {
        attempts.add(uri.pathSegments.last);
        if (uri.path.endsWith('.delta.json')) await Completer<void>().future;
      }, delta: true);
      g.installed = {
        'dev': true,
        'version': '1.0.0',
        'digest': digest([42]),
      };
      await g.install();
      expect(attempts, ['$id.delta.json', '$id-2.0.0-Linux-x86_64.tar.gz']);
      // The synthetic fallback archive cannot install. Even if the client
      // declines to retry, losing both the error and fallback is incorrect.
      expect(
        g.problem,
        isNotNull,
        reason: 'No successful install, no user cancellation',
      );
    },
    timeout: const Timeout(Duration(seconds: 55)),
  );
  test(
    'explicit user cancellation during metadata cannot start a full download',
    () async {
      final started = Completer<void>(), release = Completer<void>();
      final calls = <String>[];
      final g = await game(tmp, store, 2, [1, 2, 3], (uri) async {
        calls.add(uri.pathSegments.last);
        if (!started.isCompleted) started.complete();
        await release.future;
      }, delta: true);
      g.installed = {
        'dev': true,
        'version': '1.0.0',
        'digest': digest([42]),
      };
      final action = g.install();
      await started.future.timeout(const Duration(seconds: 5));
      g.cancel();
      release.complete();
      await action;
      expect(calls, ['$id.delta.json']);
      expect(g.problem, isNull);
      expect(g.action, isNull);
      expect(await store.localEntry(id), isNull);
    },
  );
}
