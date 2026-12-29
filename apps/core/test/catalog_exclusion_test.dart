import 'dart:convert';
import 'package:core_app/data/github.dart';
import 'package:core_app/data/lan_target.dart' show sharedProjects;
import 'package:core_app/data/library.dart';
import 'package:core_app/data/trusted_targets.dart';
import 'package:core_app/main.dart' show CoreApp;
import 'package:core_app/platform/catalog_link.dart' show Item;
import 'package:core_app/platform/device.dart';
import 'package:flutter/services.dart' show rootBundle, AssetManifest;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart' show TextField;
import 'package:shared_preferences/shared_preferences.dart';

// This package belongs only to the upgrade regression fixture.
const _package = 'com.solaroid.roid';
final _id = _package.split('.').last;

class _Phone extends Device {
  final checked = <String?>[];
  @override
  bool get android => true;
  @override
  bool get linux => false;
  @override
  bool get windows => false;
  @override
  bool get secureStorage => false;
  @override
  Future<List<String>> supportedAbis() async => ['arm64-v8a'];
  @override
  Future<int?> androidApi() async => 35;
  @override
  Future<Map<String, dynamic>> status(String id, String? packageId) async {
    checked.add(packageId);
    return {
      'phase': 'none',
      if (packageId == _package) ...{'version': '1.0.0', 'identity': 'fixture'},
    };
  }
}

void main() {
  testWidgets(
    'Removed app stays out of search, updates and paired inventory after upgrade',
    (t) async {
      SharedPreferences.setMockInitialValues({
        'release.development.$_id': true,
        'autoUpdate.$_id.dev': true,
        'autoUpdate.pending.$_id.dev': true,
        'cache.v1.$_id': jsonEncode({
          'releases': [
            {
              'tag_name': 'dev',
              'name': '${_id.toUpperCase()} 2.0.0-dev.2',
              'prerelease': true,
            },
          ],
        }),
        'commits.cache.v2': jsonEncode({
          'entries': [
            {
              'projectId': _id,
              'commit': {'sha': 'a' * 40},
              'dev': true,
            },
          ],
        }),
      });
      final requests = <Uri>[];
      final phone = _Phone();
      final library = Library(
        preferences: await SharedPreferences.getInstance(),
        device: phone,
        github: GitHub(
          client: MockClient((request) async {
            requests.add(request.url);
            return http.Response('[]', 200);
          }),
        ),
      );
      addTearDown(library.dispose);
      await t.runAsync(library.init);
      expect(library.error, isNull);
      await t.pumpWidget(CoreApp(library: library));
      await t.pumpAndSettle();
      final search = find.byType(TextField);
      await t.enterText(search, 'tipstroke');
      await t.pumpAndSettle();
      expect(find.text('TipStroke'), findsOneWidget);
      await t.enterText(search, _id);
      await t.pumpAndSettle();
      expect(find.text(_id.toUpperCase()), findsNothing);
      expect(
        library.projects.any(
          (p) =>
              p.id == _id ||
              p.packageId == _package ||
              p.devPackageId == _package,
        ),
        isFalse,
      );
      expect(library.states.containsKey(_id), isFalse);
      expect(library.commits.any((c) => c.project.id == _id), isFalse);
      final assets = (await t.runAsync(
        () => AssetManifest.loadFromAssetBundle(rootBundle),
      ))!;
      expect(assets.listAssets(), isNot(contains('assets/icons/$_id.png')));
      await t.tap(find.text('Updates'));
      await t.pumpAndSettle();
      expect(find.text('You’re up to date'), findsOneWidget);
      final targets = TrustedTargets(library, const []);
      addTearDown(targets.dispose);
      expect(() => Item.values.byName(_id), throwsArgumentError);
      expect(sharedProjects.values, isNot(contains(_id)));
      final rows = await targets.inventory(Item.values.toSet(), () => true);
      expect(rows.map((row) => row.item), contains(Item.tipstroke));
      expect(rows.map((row) => sharedProjects[row.item]), isNot(contains(_id)));
      expect(phone.checked, isNot(contains(_package)));
      expect(requests, isEmpty);
    },
  );
}
