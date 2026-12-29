import 'dart:convert';
import 'dart:io';

import 'package:core_app/data/game_catalog.dart';
import 'package:core_app/data/github.dart';
import 'package:core_app/data/library.dart';
import 'package:core_app/data/mac_manager.dart';
import 'package:core_app/data/mac_updates.dart';
import 'package:core_app/data/update_queue.dart';
import 'package:core_app/domain/mac_release.dart';
import 'package:core_app/domain/project.dart';
import 'package:core_app/platform/device.dart';
import 'package:core_app/platform/mac_native.dart';
import 'package:core_app/platform/mac_store.dart';
import 'package:core_app/platform/mac_store_stub.dart'
    if (dart.library.io) 'package:core_app/platform/mac_store.dart'
    as platform;
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'mac_catalog_test.dart' show feed, game, witness;

class _Mac extends Device {
  @override
  bool get macSupported => true;
  @override
  bool get mac => true;
  @override
  bool get android => false;
}

// Exercise the actual catalogs, downloader, extractor and managed swaps.
// Substitute only the macOS calls, with tiny bundles in a disposable home.
class _Host extends MacNative {
  bool running = false;
  void Function()? beforeCommit;
  @override
  Future<void> mark(Directory app, MacRelease release) async {
    beforeCommit?.call();
  }

  @override
  Future<MacInstalled> inspect(
    Directory app,
    MacRelease release, {
    required bool managed,
  }) async {
    final data = await File('${app.path}/Contents/Info.plist').readAsString();
    final fields = data.split(':');
    return MacInstalled(version: fields.first, build: int.parse(fields.last));
  }

  @override
  Future<void> requireIdle(Directory app, MacRelease release) async {
    if (running && !release.self) throw StateError('Running');
  }

  @override
  void activate(Directory candidate, Directory live, {required bool swap}) {
    final path = live.path;
    if (swap) live.renameSync('$path.old');
    candidate.renameSync(path);
    if (swap) Directory('$path.old').renameSync(candidate.path);
  }
}

void main() {
  if (!Platform.isLinux && !Platform.isMacOS) return;
  final bytes = <String, List<int>>{};
  setUpAll(() async {
    final result = await Process.run('python3', [
      '-c',
      r'''
import base64,io,zipfile
for app,version in [('Elemental','0.39.0:2'),('Core','0.1.0:5')]:
    buf=io.BytesIO()
    with zipfile.ZipFile(buf,'w') as z:
        z.writestr(app+'.app/Contents/Info.plist',version)
    print(base64.b64encode(buf.getvalue()).decode())
''',
    ]);
    expect(result.exitCode, 0);
    final data = LineSplitter.split(result.stdout as String).map(base64Decode);
    bytes['elemental'] = data.first;
    bytes['core'] = data.last;
  });

  late Directory home;
  late Library library;
  late _Host host;
  late File eos;
  late UpdateQueue queue;
  late List<String> downloads;
  late bool offline, corrupt;
  late String catalog;
  File seed(String name, String version) {
    final file = File(
      '${home.path}/Applications/$name.app/Contents/Info.plist',
    );
    file.createSync(recursive: true);
    return file..writeAsStringSync(version);
  }

  setUp(() async {
    home = Directory.systemTemp.createTempSync('core-mac-updates-');
    addTearDown(() => home.deleteSync(recursive: true));
    eos = seed('Core Library/Elemental', '0.38.0:1');
    seed('Core', '0.1.0:4');
    host = _Host();
    downloads = [];
    offline = corrupt = false;
    final store = MacStore.forTesting(
      home: home,
      native: host,
      runningExecutable:
          '${home.path}/Applications/Core.app/Contents/MacOS/Core',
      runningBuild: 4,
    );
    final seedRecords =
        (jsonDecode(File('assets/macos-v1.json').readAsStringSync())['releases']
                as List)
            .cast<Map<String, dynamic>>();
    final core = seedRecords.singleWhere((r) => r['id'] == 'core');
    final trans = seedRecords.singleWhere((r) => r['id'] == 'trans');
    catalog = feed(1, [
      for (final r in [
        game(2),
        {
          ...core,
          'build': 5,
          'tag': 'macos-v0.1.0-preview.5',
          'filename': 'Core-0.1.0-preview.5-macOS-universal.zip',
        },
      ])
        {
          ...r,
          'size': bytes[r['id']]!.length,
          'sha256': sha256.convert(bytes[r['id']]!).toString(),
        },
      witness(),
      trans,
    ]);
    final client = MockClient((request) async {
      if (offline) return http.Response('', 503);
      if (request.url == MacCatalog.endpoint) {
        return http.Response(catalog, 200);
      }
      final id = request.url.pathSegments.last.startsWith('Core-')
          ? 'core'
          : 'elemental';
      downloads.add(id);
      final data = bytes[id]!.toList();
      if (corrupt) data.last ^= 1;
      return http.Response.bytes(data, 200);
    });
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    library = Library(
      device: _Mac(),
      preferences: prefs,
      github: GitHub(client: client),
      mac: MacManager(
        MacCatalog(prefs, client, catalog),
        store: store as platform.MacStore,
        cache: Directory('${home.path}/cache'),
        arm64: false,
      ),
    );
    addTearDown(library.dispose);
    library.projects =
        (jsonDecode(File('assets/catalog.json').readAsStringSync()) as List)
            .cast<Map<String, dynamic>>()
            .map(Project.fromJson)
            .toList();
    queue = UpdateQueue(MacUpdates(library), (_, _, _) async => false);
    addTearDown(queue.dispose);
  });

  test(
    'Update all runs once, installs verified game, stages Core last and keeps previous copy',
    () async {
      await queue.scan();
      expect(queue.rows.map((r) => r.item.id), ['elemental', 'core']);
      expect(queue.rows.last.item.version, '0.1.0-preview.5');
      final progress = <double>[];
      queue.addListener(() {
        if (queue.active?.progress case final value?) progress.add(value);
      });
      await Future.wait([queue.start(), queue.start()]);
      expect(downloads, ['elemental', 'core']);
      expect(progress, contains(1));
      expect(queue.rows.map((r) => r.stage), [
        UpdateStage.done,
        UpdateStage.restart,
      ]);
      expect(eos.readAsStringSync(), '0.39.0:2');
      expect(
        File(
          '${home.path}/Applications/.core-managed/elemental/previous/Elemental.app/Contents/Info.plist',
        ).readAsStringSync(),
        '0.38.0:1',
      );
      await queue.scan(refresh: false);
      expect(queue.rows, isEmpty);
      expect(queue.warning, contains('reopen Core'));
    },
  );

  test(
    'honors selected channel, CPU, installed-only and semantic precedence',
    () async {
      seed('Core Library/Trans', '1.0.0:1');
      eos.writeAsStringSync('0.40.0:1');
      await library.rememberChannel(
        library.projects.singleWhere((p) => p.id == 'core'),
        false,
      );
      await queue.scan();
      expect(queue.rows, isEmpty);
      expect(downloads, isEmpty);
    },
  );

  test(
    'open game disabled before download and rechecked at dispatch',
    () async {
      host.running = true;
      await queue.scan();
      expect(queue.rows.first.eligible, isFalse);
      host.running = false;
      await queue.scan(refresh: false);
      expect(queue.rows.first.eligible, isTrue);
      host.running = true;
      await queue.start();
      expect(queue.rows.first.stage, UpdateStage.failed);
      expect(downloads, isEmpty);
      expect(queue.rows.last.stage, UpdateStage.ready);
    },
  );

  test('cancel, checksum failure and retry never start a second app', () async {
    await queue.scan();
    final row = queue.rows.first;
    void stop() {
      if (queue.current?.canCancel == true) queue.cancel(row);
    }

    queue.addListener(stop);
    await queue.start(row);
    queue.removeListener(stop);
    expect(row.stage, UpdateStage.cancelled);
    expect(downloads, isEmpty);
    corrupt = true;
    await queue.start(row);
    expect(row.stage, UpdateStage.failed);
    expect(eos.readAsStringSync(), '0.38.0:1');
    corrupt = false;
    await queue.start(row);
    expect(row.stage, UpdateStage.done);
    expect(downloads, ['elemental', 'elemental']);
  });

  test('a changed channel blocks the queued release', () async {
    await queue.scan();
    await library.rememberChannel(
      library.projects.singleWhere((p) => p.id == 'elemental'),
      false,
    );
    await queue.start(queue.rows.first);
    expect(downloads, isEmpty);
    expect(queue.rows.first.stage, UpdateStage.failed);
  });

  test('a deleted app is not reinstalled during extraction', () async {
    await queue.scan();
    final live = eos.parent.parent;
    host.beforeCommit = () => live.deleteSync(recursive: true);
    await queue.start(queue.rows.first);
    expect(downloads, ['elemental']);
    expect(queue.rows.first.stage, UpdateStage.failed);
    expect(live.existsSync(), isFalse);
  });

  test(
    'offline uses saved metadata and a failed download is retryable',
    () async {
      offline = true;
      await queue.scan();
      expect(queue.warning, contains('saved'));
      await queue.start();
      expect(queue.rows.first.stage, UpdateStage.failed);
      expect(queue.rows.last.stage, UpdateStage.ready);
      offline = false;
      await queue.start(queue.rows.first);
      expect(queue.rows.first.stage, UpdateStage.done);
    },
  );
}
