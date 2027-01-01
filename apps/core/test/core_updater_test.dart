import 'dart:convert';
import 'dart:io';

import 'package:core_app/data/core_updater.dart';
import 'package:core_app/data/github.dart';
import 'package:core_app/domain/project.dart';
import 'package:core_app/platform/linux_self_update.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

final _old = '1' * 40, _next = '2' * 40;
const _version = '0.1.0-dev.56';
const _tag = 'core-linux-v$_version';
const _name = 'Core-$_version-Linux-x86_64.tar.gz';
const _web = 'https://github.com/khonager/core/releases';
const _api = '/repos/khonager/core';
const _asset = '$_api/releases/assets/99';
final _bytes = utf8.encode('verified core bundle');
final _hash = 'sha256:${sha256.convert(_bytes)}';

Map<String, dynamic> _linux() => {
  'tag_name': _tag,
  'prerelease': true,
  'draft': false,
  'published_at': '2026-12-26T12:00:00Z',
  'html_url': '$_web/tag/$_tag',
  'target_commitish': _next,
  'assets': [
    {
      'id': 99,
      'name': _name,
      'digest': _hash,
      'size': _bytes.length,
      'state': 'uploaded',
      'url': 'https://api.github.com$_asset',
      'browser_download_url': '$_web/download/$_tag/$_name',
    },
  ],
};

class _Installer extends LinuxSelfUpdate {
  bool ready = false, staged = false, fail = false;
  int attempts = 0;
  @override
  Future<void> markReady() async {
    ready = true;
  }

  @override
  Future<String?> currentSha() async => _old;
  @override
  Future<bool> pending() async => staged;
  @override
  Future<void> stage({
    required File archive,
    required String digest,
    required int size,
    required String sha,
    required String version,
  }) async {
    attempts++;
    expect(await archive.readAsBytes(), _bytes);
    expect(
      [digest, size, sha, version],
      [_hash, _bytes.length, _next, _version],
    );
    if (fail) throw StateError('Staging failed');
    staged = true;
  }
}

void main() {
  late CoreUpdater updater;
  late _Installer installer;
  late Directory cache;
  int downloads = 0;
  bool corrupt = false, interrupt = false;

  setUp(() async {
    downloads = 0;
    corrupt = false;
    interrupt = false;
    cache = await Directory.systemTemp.createTemp('core-update-');
    installer = _Installer();
    final github = GitHub(
      client: MockClient((request) async {
        final path = request.url.path;
        if (path == '$_api/releases') {
          return http.Response(jsonEncode([_linux()]), 200);
        }
        if (path == '$_api/compare/$_old...$_next') {
          return http.Response('{"status":"ahead"}', 200);
        }
        expect(request.url.toString(), '$_web/download/$_tag/$_name');
        expect(request.headers['Authorization'], isNull);
        downloads++;
        if (interrupt) {
          final cut = _bytes.length * 83 ~/ 100;
          if (downloads == 1) {
            return http.Response.bytes(_bytes.take(cut).toList(), 200);
          }
          expect(request.headers['Range'], 'bytes=$cut-');
          return http.Response.bytes(
            _bytes.sublist(cut),
            206,
            headers: {
              'content-range':
                  'bytes $cut-${_bytes.length - 1}/${_bytes.length}',
            },
          );
        }
        return http.Response.bytes(
          corrupt ? List.filled(_bytes.length, 0) : _bytes,
          200,
        );
      }),
    );
    updater = CoreUpdater(
      cache: cache,
      installer: installer,
      publicGitHub: github,
    );
  });

  test(
    'interrupted Core body resumes once and stages only verified bytes',
    () async {
      await updater.start();
      interrupt = true;
      await updater.update();
      expect(downloads, 2);
      expect(installer.attempts, 1);
      expect(updater.pending, isTrue);
    },
  );

  tearDown(() async {
    updater.dispose();
    await cache.delete(recursive: true);
  });

  test(
    'startup checks only, approval downloads once, pending blocks repeats',
    () async {
      await updater.start();
      expect(installer.ready, true);
      expect(updater.offer?.sha, _next);
      expect(downloads, 0);
      expect(installer.attempts, 0);
      expect(updater.pending, false);
      await updater.update();
      expect(updater.bytes, _bytes.length);
      expect(updater.pending, true);
      expect(updater.current, _old);
      expect(updater.busy, false);
      expect(updater.error, isNull);
      await updater.update();
      expect(downloads, 1);
      expect(installer.attempts, 1);
      expect(await cache.list().isEmpty, true);
    },
  );

  test(
    'corruption and staging failures leave current intact and allow retry',
    () async {
      await updater.start();
      corrupt = true;
      await updater.update();
      expect(installer.attempts, 0);
      expect(updater.error, contains('verification failed'));
      expect(updater.current, _old);
      expect(updater.pending, false);
      expect(updater.busy, false);

      corrupt = false;
      installer.fail = true;
      await updater.update();
      expect(downloads, 2);
      expect(installer.attempts, 1);
      expect(updater.error, isNotNull);
      expect(updater.current, _old);
      expect(updater.pending, false);

      installer.fail = false;
      await updater.update();
      expect(installer.attempts, 2);
      expect(downloads, 2);
      expect(updater.pending, true);
      expect(updater.error, isNull);
      expect(updater.current, _old);
    },
  );

  test('newer Linux prereleases do not replace Android dev', () {
    final releases = parseReleases([
      _linux(),
      {
        'tag_name': 'dev',
        'prerelease': true,
        'draft': false,
        'published_at': '2026-12-25T12:00:00Z',
        'assets': [
          {'name': 'app-arm64-v8a-release.apk'},
        ],
      },
    ]);
    expect(releases.single.tag, 'dev');
    expect(releases.single.apks.single['name'], 'app-arm64-v8a-release.apk');
  });
}
