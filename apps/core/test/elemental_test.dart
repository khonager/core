import 'dart:convert';
import 'dart:io';

import 'package:core_app/data/github.dart';
import 'package:core_app/data/library.dart';
import 'package:core_app/data/linux_download.dart';
import 'package:core_app/data/linux_game.dart';
import 'package:core_app/domain/project.dart';
import 'package:core_app/platform/device.dart';
import 'package:core_app/platform/linux_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Installed extends LinuxStore {
  @override
  Future<Map<String, dynamic>> installed(String id) async => {
    'version': '0.3.0',
    'dev': true,
    'digest': 'sha256:${'a' * 64}',
  };
  @override
  Future<bool> running(String id) async => false;
}

void main() {
  final catalog =
      (jsonDecode(File('assets/catalog.json').readAsStringSync()) as List)
          .cast<Map<String, dynamic>>()
          .map(Project.fromJson)
          .toList();
  final game = catalog.singleWhere((p) => p.id == 'elemental');
  final core = catalog.singleWhere((p) => p.id == 'core');
  final seed = game.linuxX64!['developmentFeed'];
  const web = 'https://github.com/khonager/core/releases';
  Map<String, dynamic> release(String version, String label, {String? hash}) {
    final tag = 'elemental-$version-dev.1';
    final name = 'Elemental-Crossing-v$label-Linux.tar.gz';
    return {
      'tag_name': tag,
      'target_commitish': 'b' * 40,
      'html_url': '$web/tag/$tag',
      'prerelease': true,
      'draft': false,
      'published_at': '2026-12-27T11:00:00Z',
      'assets': [
        {
          'id': 123,
          'name': name,
          'state': 'uploaded',
          'digest': hash ?? seed['digest'],
          'size': seed['size'],
          'url':
              'https://api.github.com/repos/khonager/core/releases/assets/123',
          'browser_download_url': '$web/download/$tag/$name',
        },
      ],
    };
  }

  test(
    'Element of Survival accepts only public Development builds and preserves the initial pin',
    () {
      final valid = release('0.3.0', '0.3');
      LinuxBuild? choose(Map<String, dynamic> row, {bool dev = true}) =>
          LinuxBuild.latest(game, [Release(row)], dev, Directory('absent'));
      expect(core.includesRelease(Release(valid)), false);
      expect(choose(valid)?.digest, seed['digest']);
      expect(choose(valid, dev: false), isNull);
      expect(
        choose(release('0.3.0', '0.3', hash: 'sha256:${'f' * 64}')),
        isNull,
      );
      expect(choose(release('0.2.0', '0.2')), isNull);
      expect(choose(release('0.4.0', '0.3')), isNull);
      for (final change in [
        {'tag_name': 'other-0.4.0-dev.1'},
        {'prerelease': false},
        {'draft': true},
        {'target_commitish': 'unstable'},
      ]) {
        expect(choose({...valid, ...change}), isNull);
      }
    },
  );

  test(
    'newer public previews update without borrowing credentials or changing the installed launch path',
    () async {
      SharedPreferences.setMockInitialValues({});
      final lib = Library(
        preferences: await SharedPreferences.getInstance(),
        device: Device(),
        github: GitHub(
          client: MockClient((request) async {
            expect(request.headers['Authorization'], isNull);
            expect(request.url.path, '/repos/khonager/core/releases');
            return http.Response(
              jsonEncode([
                release('0.3.0', '0.3'),
                release('0.4.0', '0.4', hash: 'sha256:${'c' * 64}'),
              ]),
              200,
            );
          }),
        )..token = 'mock-only',
      );
      addTearDown(lib.dispose);
      final item = LinuxGame(lib, game, store: _Installed());
      addTearDown(item.dispose);
      await item.refresh();
      expect(item.dev, true);
      expect(item.isPrivate, false);
      expect(item.offer?.version, '0.4.0');
      expect(item.canInstall, true);
      expect(item.executable, 'Elemental-Crossing-v0.3-Linux/elemental');
      await item.select(false);
      expect(item.offer, isNull);
    },
  );
}
