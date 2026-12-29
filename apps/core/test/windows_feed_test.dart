import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:core_app/data/game_catalog.dart';
import 'package:core_app/domain/windows_app.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/testing.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_test/flutter_test.dart';

void main() {
  final seed = File('assets/windows-v1.json').readAsStringSync();
  final base = WindowsFeed.parse(seed);
  test(
    'Trans uses the patched build and rejects substituted client configuration',
    () {
      final tr = base.builds
          .singleWhere((b) => b.release.policy == WindowsPolicy.trans)
          .release;
      expect(
        tr.url.toString(),
        'https://github.com/khonager/Trans/releases/download/dev-windows-424-1-desktop-1/trans-windows-x64-dev.zip',
      );
      expect(tr.id, 955056447);
      for (final path in ['data/flutter_assets/.env', '.env', 'data/.env']) {
        final changed = jsonDecode(seed);
        final row = (changed['releases'] as List).singleWhere(
          (r) => r['release']['project'] == 'trans',
        );
        row['files'][path] = 'sha256:${'0' * 64}';
        row['release']['inventory'] =
            'sha256:${sha256.convert(utf8.encode(jsonEncode(row['files'])))}';
        expect(
          () => WindowsFeed.parse(jsonEncode(changed)),
          throwsFormatException,
        );
      }
    },
  );
  test('Bounded Windows releases use only local policy and correct source', () {
    final unai = base.builds
        .singleWhere((b) => b.release.policy == WindowsPolicy.unai)
        .release;
    expect(
      unai.url.toString(),
      'https://github.com/khonager/UNAI/releases/download/v0.3.0-windows.dev.3/UNAI-0.3.0-dev.3-Windows-x86_64.zip',
    );
    expect(unai.id, 954962803);
    expect(unai.source, '1ab0ade06208d6de76c09f4b1c911dec404f4475');
    for (final change in <void Function(dynamic)>[
      (d) => d['releases'].removeLast(),
      (d) => d['releases'][0]['release']['repo'] = 'khonager/unlisted',
      (d) => d['releases'][0]['release']['channel'] = 'stable',
      (d) => d['releases'][0]['release']['url'] = 'https://example.invalid',
      (d) => d['releases'][0]['files']['new.exe'] = 'wrong',
      (d) => d['releases'][0]['release']['source'] = 'a' * 40,
      (d) => d['releases'][1]['release']['id'] = 954868876,
      (d) => d['revision'] = 0,
    ]) {
      final data = jsonDecode(seed);
      change(data);
      expect(
        () => WindowsFeed.parse(jsonEncode(data), previous: base),
        throwsA(anything),
      );
    }
  });
  test(
    'new offer reaches an unchanged client, failed or stale refresh preserves approved history',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      var next = jsonDecode(seed);
      final updated = jsonDecode(jsonEncode(next['releases'][1]));
      updated['release'].addAll({
        'version': '0.3.0-dev.4',
        'serial': 2,
        'id': 1234,
        'sha256': "sha256:${'a' * 64}",
        'source': 'b' * 40,
      });
      next['releases'].add(updated);
      next['revision'] = base.revision + 1;
      var hits = 0;
      final client = MockClient((r) async {
        expect(r.url, WindowsCatalog.endpoint);
        expect(r.followRedirects, false);
        expect(r.headers.containsKey('authorization'), false);
        if (hits++ == 0) {
          return http.Response(jsonEncode(next), 200, headers: {'etag': '"2"'});
        }
        expect(r.headers['if-none-match'], '"2"');
        return http.Response(seed, 200);
      });
      final catalog = WindowsCatalog(prefs, client, seed);
      addTearDown(catalog.dispose);
      await catalog.refresh();
      expect(catalog.current.builds.last.release.version, '0.3.0-dev.4');
      await catalog.refresh(force: true);
      expect(catalog.stale, true);
      expect(hits, 2);
      final restored = WindowsCatalog(prefs, client, seed);
      addTearDown(restored.dispose);
      expect(restored.current.revision, base.revision + 1);
      expect(restored.current.builds.last.release.version, '0.3.0-dev.4');
    },
  );
}
