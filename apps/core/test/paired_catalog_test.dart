import 'dart:convert';
import 'dart:io';
import 'package:core_app/data/paired_catalog.dart';
import 'package:core_app/data/linux_download.dart';
import 'package:core_app/domain/project.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final eos =
      (jsonDecode(File('assets/catalog.json').readAsStringSync()) as List)
          .cast<Map<String, dynamic>>()
          .map(Project.fromJson)
          .singleWhere((p) => p.id == 'elemental');
  const denied = {'state': 'rejected'};
  late PairedCatalog session;
  var reads = 0;
  PairedCatalog create({
    String cap = 'update',
    String? old = '0.10.0',
    bool revoke = false,
    bool expire = false,
    bool stop = false,
    bool fail = false,
  }) {
    var active = true;
    return session = PairedCatalog(
      project: eos,
      lifetime: expire ? Duration.zero : const Duration(seconds: 30),
      granted: (op) => active && op == cap,
      installed: (id) async {
        reads++;
        if (old == null) return null;
        if (fail) throw StateError('private file path');
        return {
          'version': old,
          'dev': true,
          'files': {'private': 'private'},
        };
      },
      resolve: (p) async {
        if (revoke) active = false;
        if (stop) session.stop();
        return LinuxBuild(
          version: '0.15.0',
          dev: true,
          digest: 'sha256:${"a" * 64}',
          size: 100,
          assetId: 22,
          sha: 'b' * 40,
          publicDownload: Uri.https(
            'github.com',
            '/khonager/core/releases/download/example',
          ),
        );
      },
    );
  }

  Map<String, dynamic> request() => {
    'op': 'update',
    'nonce': session.nonce,
    'project': 'elemental',
    'channel': 'Development',
    'version': '0.15.0',
  };
  test('only one request including concurrent replay', () async {
    create();
    final req = request();
    final first = session.handle(req);
    expect(await session.handle(req), denied);
    expect((await first)['state'], 'eligible-for-local-review');
    create();
    expect(await session.handle(req), denied);
  });
  test('deny before any disk read', () async {
    reads = 0;
    for (final patch in [
      {'op': 'launch'},
      {'url': 'https://example.org'},
      {'project': 'core'},
      {'channel': 'Stable'},
      {'nonce': 'stale'},
      {'version': 1},
    ]) {
      create();
      expect(await session.handle({...request(), ...patch}), denied);
    }
    create(cap: 'inventory');
    expect(await session.handle(request()), denied);
    create(expire: true);
    expect(await session.handle(request()), denied);
    create().stop();
    expect(await session.handle(request()), denied);
    expect(reads, 0);
  });
  test(
    'withdrawal during resolution, failed receipt, stale request and downgrade',
    () async {
      create(revoke: true);
      expect(await session.handle(request()), denied);
      create(stop: true);
      expect(await session.handle(request()), denied);
      create(fail: true);
      expect(await session.handle(request()), denied);
      create(old: '0.16.0');
      expect(await session.handle(request()), denied);
      create();
      expect(await session.handle(request()..['version'] = '0.14.0'), denied);
    },
  );
  test(
    'first installs require an empty library and an independent grant',
    () async {
      create(old: null);
      expect(await session.handle(request()..['op'] = 'install'), denied);
      create(cap: 'install');
      expect(await session.handle(request()..['op'] = 'install'), denied);
      create(old: null);
      expect(await session.handle(request()), denied);
      create(old: null, cap: 'install');
      final result = await session.handle(request()..['op'] = 'install');
      expect(result['state'], 'eligible-for-local-review');
      expect(result['op'], 'install');
    },
  );
  test('inventory projection and separate permission', () async {
    create();
    expect(
      await session.handle({'op': 'inventory', 'nonce': session.nonce}),
      denied,
    );
    create(cap: 'inventory');
    expect(await session.handle({'op': 'inventory', 'nonce': session.nonce}), {
      'state': 'online',
      'installed': [
        {'project': 'elemental', 'channel': 'Development', 'version': '0.10.0'},
      ],
    });
  });
}
