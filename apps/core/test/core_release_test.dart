import 'dart:convert';

import 'package:core_app/data/core_release.dart';
import 'package:core_app/data/github.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

final _current = 'a' * 40;
final _next = 'b' * 40;
const _base = '/repos/khonager/core';
const _web = 'https://github.com/khonager/core/releases';

Map<String, dynamic> _release({String version = '0.1.0-dev.10', String? sha}) {
  final tag = 'core-linux-v$version';
  final name = 'Core-$version-Linux-x86_64.tar.gz';
  return {
    'tag_name': tag,
    'target_commitish': sha ?? _next,
    'draft': false,
    'prerelease': true,
    'published_at': '2026-12-26T14:00:00Z',
    'html_url': '$_web/tag/$tag',
    'assets': [
      <String, dynamic>{
        'name': name,
        'state': 'uploaded',
        'size': 512,
        'digest': 'sha256:${'c' * 64}',
        'id': 42,
        'url': 'https://api.github.com$_base/releases/assets/42',
        'browser_download_url': '$_web/download/$tag/$name',
      },
    ],
  };
}

GitHub _github(
  List<dynamic> releases, {
  Object comparison = const {'status': 'ahead'},
  int code = 200,
  List<String>? requests,
}) => GitHub(
  client: MockClient((r) async {
    final url = r.url;
    requests?.add(url.path);
    expect(r.method, 'GET');
    expect(url.host, 'api.github.com');
    expect(url.scheme, 'https');
    expect(r.headers.containsKey('If-Modified-Since'), true);
    if (url.path == '$_base/releases') {
      final page = int.parse(url.queryParameters['page']!);
      final count = int.parse(url.queryParameters['per_page']!);
      final batch = releases.skip((page - 1) * count).take(count).toList();
      return http.Response(jsonEncode(batch), 200);
    }
    expect(url.path, '$_base/compare/$_current...$_next');
    return http.Response(jsonEncode(comparison), code);
  }),
);

void main() {
  test(
    'paginates raw releases, chooses by semantic version, checks exact source ancestry',
    () async {
      final requests = <String>[];
      final github = _github([
        _release(version: '0.1.0-dev.9', sha: _current),
        ...List.filled(99, {'tag_name': 'dev'}),
        _release(),
      ], requests: requests);
      final offer = await checkCoreRelease(github, _current);
      expect(coreReleaseProject.repository, 'khonager/core');
      expect(offer?.version, '0.1.0-dev.10');
      expect(offer?.sha, _next);
      expect(offer?.assetId, 42);
      expect(offer?.dev, true);
      expect(offer?.digest, 'sha256:${'c' * 64}');
      expect(offer?.size, 512);
      expect(requests, [
        '$_base/releases',
        '$_base/releases',
        '$_base/compare/$_current...$_next',
      ]);
      final bumped = await checkCoreRelease(
        _github([
          _release(version: '0.9.0-dev.200', sha: _current),
          _release(version: '1.0.0-dev.1'),
        ]),
        _current,
      );
      expect(bumped?.version, '1.0.0-dev.1');
    },
  );

  test(
    'invalid, unknown, unchanged and non-descendant commits cannot update',
    () async {
      final requests = <String>[];
      final gh = _github([_release()], requests: requests);
      for (final sha in [
        '',
        'unstable',
        'a' * 7,
        'A' * 40,
        '0' * 40,
        'a' * 41,
      ]) {
        expect(await checkCoreRelease(gh, sha), isNull);
      }
      expect(requests, isEmpty);
      expect(await checkCoreRelease(gh, _next), isNull);
      for (final comparison in [
        {'status': 'behind'},
        {'status': 'diverged'},
        {'status': 'identical'},
        {},
        {
          'status': 'ahead',
          'merge_base_commit': {'sha': 'wrong'},
        },
      ]) {
        expect(
          await checkCoreRelease(
            _github([_release()], comparison: comparison),
            _current,
          ),
          isNull,
        );
      }
      expect(
        await checkCoreRelease(_github([_release()], code: 404), _current),
        isNull,
      );
      expect(
        await checkCoreRelease(
          _github([_release(sha: _current), _release(version: '0.1.0-dev.9')]),
          _current,
        ),
        isNull,
      );
    },
  );

  test('rejects invalid channel, metadata, tags, and ambiguous builds', () async {
    for (final change in [
      {'draft': true},
      {'prerelease': false},
      {'published_at': null},
      {
        'html_url':
            'https://github.com/other/core/releases/tag/core-linux-v0.1.0-dev.10',
      },
      {'target_commitish': 'main'},
      {'target_commitish': 'B' * 40},
      {'tag_name': 'dev'},
      {'assets': null},
    ]) {
      final release = _release()..addAll(change);
      expect(
        await checkCoreRelease(_github([release]), _current),
        isNull,
        reason: change.toString(),
      );
    }
    for (final version in [
      '1.0',
      '01.0.0-dev.2',
      '1.0.0-dev.0',
      '1.0.0-dev.1/../bad',
      '1.0.0-rc.1',
    ]) {
      expect(
        await checkCoreRelease(_github([_release(version: version)]), _current),
        isNull,
      );
    }
    expect(
      await checkCoreRelease(
        _github([_release(), _release(sha: _current)]),
        _current,
      ),
      isNull,
    );
  });

  test(
    'rejects forged asset links, size, checksum, id, upload state and duplicates',
    () async {
      for (final change in [
        {'url': 'https://api.github.com$_base/releases/assets/43'},
        {'browser_download_url': 'https://untrusted.invalid/download'},
        {'state': 'open'},
        {'size': 0},
        {'size': 128 * 1024 * 1024 + 1},
        {'id': 0},
        {'id': '42'},
        {'digest': 'sha256:abc'},
        {'name': 'Core-0.1.0-dev.9-Linux-x86_64.tar.gz'},
      ]) {
        final release = _release();
        release['assets'][0].addAll(change);
        expect(
          await checkCoreRelease(_github([release]), _current),
          isNull,
          reason: change.toString(),
        );
      }
      final release = _release();
      release['assets'].add(release['assets'][0]);
      expect(await checkCoreRelease(_github([release]), _current), isNull);
    },
  );
}
