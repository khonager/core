import 'package:core_app/domain/game_delivery.dart';
import 'package:core_app/domain/project.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

const _repo = 'khonager/demo';
const _web = 'https://github.com/$_repo/releases';
const _api = 'https://api.github.com/repos/$_repo/releases/assets/42';
const _windows = 'Demo-1.1-Windows-x86_64.zip';
const _testFlight = 'https://testflight.apple.com/join/ABCd1234';

Project _project(Map<String, dynamic>? routes, {String repo = _repo}) =>
    Project.fromJson({
      'id': 'demo',
      'name': 'Demo',
      'description': '',
      'repository': repo,
      'gameDelivery': routes,
    });

Map<String, dynamic> _spec(String name, String tag) => {
  'tag': tag,
  'name': name,
  'size': 1234,
  'digest': 'sha256:${'a' * 64}',
};

Release _release(String name, String tag) => Release({
  'tag_name': tag,
  'draft': false,
  'prerelease': tag.contains('-'),
  'published_at': '2026-12-26T00:00:00Z',
  'html_url': '$_web/tag/$tag',
  'assets': [
    {
      ...(_spec(name, tag)..remove('tag')),
      'id': 42,
      'state': 'uploaded',
      'url': _api,
      'browser_download_url': '$_web/download/$tag/$name',
    },
  ],
});

void main() {
  const tag = 'v1.1.0';
  final project = _project({'windowsX64': _spec(_windows, tag)});
  GameDelivery? windows(
    List<Release> releases, {
    Project? from,
    bool dev = false,
  }) => GameDelivery.resolve(
    from ?? project,
    releases,
    TargetPlatform.windows,
    dev,
  );

  test(
    'pinned version and channel only, never a newer or duplicate release',
    () {
      final release = _release(_windows, tag);
      final next = _release('Demo-1.2-Windows-x86_64.zip', 'v1.2.0');
      expect(windows([next, release])?.url, '$_web/download/$tag/$_windows');
      expect(windows([next]), isNull);
      expect(windows([release, release]), isNull);
      expect(windows([release], dev: true), isNull);
      expect(windows([release], from: _project(null)), isNull);
      expect(
        windows([
          release,
        ], from: _project(project.gameDelivery, repo: 'other/demo')),
        isNull,
      );
      for (final platform in TargetPlatform.values.where(
        (p) => p != TargetPlatform.windows,
      )) {
        expect(
          GameDelivery.resolve(project, [release], platform, false),
          isNull,
        );
      }
    },
  );

  test('only approved universal macOS formats and matching prereleases', () {
    const beta = 'v1.1.0-beta.2';
    for (final suffix in ['zip', 'dmg', 'pkg', 'zip.exe']) {
      final name = 'Demo-1.1-macOS-universal.$suffix';
      final mac = _project({'macosUniversal': _spec(name, beta)});
      final releases = [_release(name, beta)];
      expect(
        GameDelivery.resolve(mac, releases, TargetPlatform.macOS, false),
        isNull,
      );
      expect(
        GameDelivery.resolve(mac, releases, TargetPlatform.macOS, true)?.url,
        ['zip', 'dmg'].contains(suffix) ? '$_web/download/$beta/$name' : null,
      );
    }
  });

  test('native releases require Development and an exact published asset', () {
    const native = 'native-v0.1.0';
    for (final (platform, route, name) in [
      (TargetPlatform.windows, 'windowsX64', 'Demo-Windows-x86_64.zip'),
      (TargetPlatform.macOS, 'macosUniversal', 'Demo-macOS-universal.zip'),
    ]) {
      final spec = _spec(name, native)..['id'] = 42;
      final game = _project({route: spec});
      final release = _release(name, native);
      GameDelivery? resolve(bool dev) =>
          GameDelivery.resolve(game, [release], platform, dev);

      expect(resolve(true)?.url, '$_web/download/$native/$name');
      expect(resolve(false), isNull);
      release.json['prerelease'] = false;
      expect(resolve(false), isNull);
      expect(resolve(true), isNull);
      release.json['prerelease'] = true;
      for (final id in [null, 0, 43, '42', 42.0]) {
        spec['id'] = id;
        expect(resolve(true), isNull, reason: 'pin $id');
      }
      spec['id'] = 42;
      release.json['assets'][0].addAll({
        'id': 43,
        'url': 'https://api.github.com/repos/$_repo/releases/assets/43',
      });
      expect(resolve(true), isNull);
      spec.remove('id');
      expect(resolve(true)?.url, '$_web/download/$native/$name');
    }
  });

  test('native tag syntax does not authorize other prefixes or suffixes', () {
    for (final invalid in [
      'native-v0.1',
      'native-0.1.0',
      'native-v0.1.0-beta',
      'other-v0.1.0',
      'native-v0.1.0/../dev',
    ]) {
      final route = _project({'windowsX64': _spec(_windows, invalid)});
      expect(
        windows([_release(_windows, invalid)], from: route, dev: true),
        isNull,
      );
    }
  });

  test('rejects missing, malformed, draft or cross-repository metadata', () {
    for (final override in [
      {'tag_name': null},
      {'draft': true},
      {'prerelease': true},
      {'published_at': null},
      {'published_at': 'bad'},
      {'assets': 42},
      {'html_url': 'https://example.org'},
    ]) {
      final release = _release(_windows, tag);
      release.json.addAll(override);
      expect(windows([release]), isNull, reason: override.toString());
    }
    for (final override in [
      {'name': '../../$_windows'},
      {'digest': 'sha256:${'b' * 64}'},
      {'size': 1235},
      {'size': 1234.0},
      {'id': 0},
      {'id': '42'},
      {'state': 'open'},
      {'url': 'https://api.github.com/repos/other/demo/releases/assets/42'},
      {'url': '${_api}1'},
      {'browser_download_url': '$_web/download/$tag/$_windows?token=private'},
      {
        'browser_download_url':
            'https://github.com.evil.invalid/$_repo/releases/download/$tag/$_windows',
      },
    ]) {
      final release = _release(_windows, tag);
      release.json['assets'][0].addAll(override);
      expect(windows([release]), isNull, reason: override.toString());
    }
    final duplicate = _release(_windows, tag);
    duplicate.json['assets'].add(duplicate.json['assets'][0]);
    expect(windows([duplicate]), isNull);
  });

  test(
    'unsafe catalog values cannot supply a destination even if mirrored by GitHub',
    () {
      for (final name in [
        '../$_windows',
        'url?$_windows',
        'fake%2F$_windows',
        'demo.exe',
      ]) {
        final malformed = _project({'windowsX64': _spec(name, tag)});
        expect(windows([_release(name, tag)], from: malformed), isNull);
      }
      for (final item in [
        null,
        42,
        {},
        {'size': -1},
        _spec(_windows, 'v1.1.0/../dev'),
      ]) {
        expect(
          windows([
            _release(_windows, tag),
          ], from: _project({'windowsX64': item})),
          isNull,
        );
      }
    },
  );

  test('iOS trusts only the exact catalog TestFlight invitation', () {
    for (final dev in [false, true]) {
      expect(
        GameDelivery.resolve(
          _project({'testFlight': _testFlight}),
          [],
          TargetPlatform.iOS,
          dev,
        )?.url,
        _testFlight,
      );
    }
    for (final link in [
      null,
      123,
      'http://testflight.apple.com/join/ABCd1234',
      '$_testFlight#token',
      '$_testFlight?ref=bad',
      '$_testFlight/extra',
      '$_testFlight-',
      'https://testflight.apple.com@evil.example/join/ABCd1234',
      'https://testflight.apple.com.evil.example/join/ABCd1234',
      'itms-services://?action=download-manifest',
    ]) {
      expect(
        GameDelivery.resolve(
          _project({'testFlight': link}),
          [],
          TargetPlatform.iOS,
          false,
        ),
        isNull,
      );
    }
  });
}
