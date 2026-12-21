import 'package:core_app/domain/project.dart';
import 'package:core_app/main.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'github_test.dart' show project, release;
import 'widget_test.dart' show AndroidTestDevice, library;

final head = 'a' * 40;
final base = 'b' * 40;
final older = 'c' * 40;
final digest = 'sha256:${'1' * 64}';
final update = 'sha256:${'2' * 64}';

Release build(String sha, String hash, {bool dev = false}) {
  final data = release(dev ? 'dev' : 'v1.2.0', dev, '2026-09-01');
  data['target_commitish'] = sha;
  data['assets'][0]['digest'] = hash;
  return Release(data);
}

Map<String, dynamic> commit(String sha, String parent, String title, int day) =>
    {
      'sha': sha,
      'parents': [
        {'sha': parent},
      ],
      'html_url': 'https://github.com/khonager/Trans/commit/$sha',
      'commit': {
        'message': title,
        'committer': {'date': '2026-10-0${day}T12:00:00Z'},
      },
    };

class InstalledDevice extends AndroidTestDevice {
  String? hash = digest;
  String? devHash;
  @override
  Future<Map<String, dynamic>> status(String id, String? packageId) async => {
    'phase': 'none',
    if (id == 'trans.dev' && devHash != null) ...{
      'identity': 'dev-$devHash',
      'version': '1.2.0',
    },
    if (id == 'trans.stable' && hash != null) ...{
      'identity': 'installation-$hash',
      'version': '1.2.0',
    },
  };

  @override
  Future<String?> installedDigest(String packageId, String identity) async =>
      packageId == 'de.khonager.trans.unstable' && identity == 'dev-$devHash'
      ? devHash
      : packageId == 'de.khonager.trans' && identity == 'installation-$hash'
      ? hash
      : null;
}

void main() {
  test('requires an exact APK, channel, and unambiguous full source SHA', () {
    final releases = [build(base, digest, dev: true)];
    expect(installedSource(releases, true, digest, null), base);
    expect(installedSource(releases, false, digest, null), isNull);
    expect(installedSource(releases, true, update, null), isNull);
    for (final ref in ['main', 'dev', base.substring(0, 7), head]) {
      expect(
        installedSource(
          [...releases, build(ref, digest, dev: true)],
          true,
          digest,
          null,
        ),
        isNull,
      );
    }
    expect(installedSource([], true, digest, '$digest:$base'), base);
    expect(installedSource([], true, update, '$digest:$base'), isNull);
  });

  test(
    'rolling build notes require the publisher format and installed version',
    () {
      final release = build('main', digest, dev: true);
      release.json['body'] =
          'Version: 0.1.3-dev.22\n\nLatest dev build from $base.';
      String? resolve(String version) => installedSource(
        [release],
        true,
        digest,
        null,
        repository: 'khonager/TipStroke',
        installedVersion: version,
      );
      expect(resolve('0.1.3-dev.22'), base);
      expect(resolve('0.1.3-dev.222'), isNull);
      release.json['body'] = '${release.notes} extra';
      expect(resolve('0.1.3-dev.22'), isNull);
    },
  );

  test('requires a visible, connected boundary below the head', () {
    final rows = [
      ProjectCommit(project: project, json: commit(head, base, 'New', 3)),
      ProjectCommit(project: project, json: commit(base, older, 'Base', 2)),
      ProjectCommit(project: project, json: commit(older, '', 'Old', 1)),
    ];
    expect(installedBoundary([], base), isNull);
    expect(installedBoundary(rows, null), isNull);
    expect(installedBoundary(rows, head), isNull);
    expect(installedBoundary(rows, base.substring(0, 7)), isNull);
    expect(installedBoundary(rows.take(2).toList(), older), isNull);
    expect(installedBoundary(rows, older), 2);
    expect(installedBoundary([rows.first, rows.last], older), isNull);
  });

  testWidgets('stable and development installations resolve independently', (
    tester,
  ) async {
    final device = InstalledDevice()..devHash = update;
    final lib = (await tester.runAsync(() => library(device: device)))!;
    addTearDown(lib.dispose);
    final trans = lib.projects.singleWhere((p) => p.id == 'trans');
    lib.states['trans']!.releases = [
      build(base, digest),
      build(head, update, dev: true),
    ];
    expect(
      await lib.verifySource(trans, false, lib.installIdentity(trans, false)!),
      base,
    );
    expect(
      await lib.verifySource(trans, true, lib.installIdentity(trans, true)!),
      head,
    );
    device.devHash = null;
    await lib.pollDevice();
    expect(lib.installIdentity(trans, true), isNull);
    expect(
      await lib.verifySource(trans, false, lib.installIdentity(trans, false)!),
      base,
    );
  });

  testWidgets(
    'project details follow installed bytes across refresh, replacement and removal',
    (tester) async {
      final device = InstalledDevice();
      final lib = (await tester.runAsync(
        () => library(
          device: device,
          stableCommits: [
            commit(head, base, 'New change', 3),
            commit(base, older, 'Installed change', 2),
          ],
        ),
      ))!;
      addTearDown(lib.dispose);
      final state = lib.states['trans']!;
      state.releases = [build(base, digest)];
      await tester.pumpWidget(CoreApp(library: lib));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'trans');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Trans'));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView).last, const Offset(0, -3000));
      await tester.pumpAndSettle();
      final marker = find.text('Not installed ↑');
      expect(marker, findsOneWidget);
      final y = tester.getCenter(marker).dy;
      expect(tester.getCenter(find.text('New change')).dy, lessThan(y));
      expect(
        tester.getCenter(find.text('Installed change')).dy,
        greaterThan(y),
      );

      state.releases = [build(head, update)];
      lib.changed();
      await tester.pumpAndSettle();
      expect(marker, findsOneWidget);
      for (final hash in [update, 'sha256:${'3' * 64}', digest, null]) {
        device.hash = hash;
        await lib.pollDevice();
        await tester.pumpAndSettle();
        expect(marker, hash == digest ? findsOneWidget : findsNothing);
        if (hash == update) {
          state.releases = [build(base, digest), build(head, update)];
        }
      }
    },
  );
}
