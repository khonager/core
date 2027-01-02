import 'package:core_app/main.dart' show CoreApp;
import 'package:core_app/domain/project.dart';
import 'package:core_app/ui/app_status.dart';
import 'package:core_app/ui/library_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'widget_test.dart' show AndroidTestDevice, library;
import 'android_updates_test.dart' show release;
import 'github_test.dart' show run;

BuildRun buildRun(
  int id,
  String name,
  String result, {
  String branch = 'unstable',
}) => BuildRun({
  ...run(id, id, result, status: result == 'queued' ? 'queued' : 'completed'),
  'name': name,
  'head_branch': branch,
});

void main() {
  testWidgets('Android library binds to selected build, APK and local job', (
    t,
  ) async {
    final lib = (await t.runAsync(() => library(device: AndroidTestDevice())))!;
    addTearDown(lib.dispose);
    final p = lib.projects.firstWhere((p) => p.id == 'tipstroke');
    final s = lib.states[p.id]!;
    final failed = buildRun(3, 'Android dev release', 'failure');
    final running = buildRun(4, 'Android dev release', 'queued');
    final passed = buildRun(5, 'Android dev release', 'success');
    final others = [
      buildRun(9, 'Windows dev release', 'failure'),
      buildRun(8, 'Android stable', 'failure', branch: 'main'),
      buildRun(7, 'Android CI', 'failure'),
    ];
    AppTone tone() => AppStatus.resolve(lib, p, true).tone;
    lib.installed[p.packageId!] = '1.0.0';
    s.releases = [release(p, dev: true, name: 'TipStroke-x86_64.apk')];
    s.recentRuns = [...others, passed, failed];
    expect(tone(), AppTone.neutral);
    s.releases = [];
    expect(tone(), AppTone.neutral);
    s.releases = [release(p, dev: true, name: 'TipStroke-arm64-v8a.apk')];
    expect(tone(), AppTone.available);
    lib.installed[p.packageId!] = '2.0.0';
    expect(tone(), AppTone.neutral);
    lib.installed[p.packageId!] = '1.0.0';
    s.recentRuns = [...others, failed];
    expect(tone(), AppTone.failed);
    s.recentRuns = [...others, running, failed];
    expect(tone(), AppTone.building);
    final key = lib.updateKey(p, true);
    lib.downloads[key] = {'phase': 'downloading', 'progress': .28};
    expect(tone(), AppTone.transfer);
    expect(AppStatus.resolve(lib, p, false).tone, AppTone.failed);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppRow(
            project: p,
            state: s,
            onTap: () {},
            signal: AppStatus.resolve(lib, p, true),
            transfer: lib.downloads[key],
          ),
        ),
      ),
    );
    expect(find.text('Downloading · 28%'), findsOneWidget);
    expect(
      t
          .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .value,
      .28,
    );
    lib.downloads.clear();
    final trace = lib.projects.firstWhere((p) => p.id == 'trace');
    final ts = lib.states[trace.id]!;
    ts.recentRuns = [
      ...others,
      BuildRun({
        ...run(13, 24, '', status: 'in_progress'),
        'head_branch': 'qa/restore-dev114',
        'path': '.github/workflows/history-lab.yml',
        'name': 'Android history lab',
      }),
    ];
    expect(AppStatus.resolve(lib, trace, true).tone, AppTone.building);
    s.recentRuns = [
      BuildRun({...failed.json, 'updated_at': '2025-01-01T00:00:00Z'}),
    ];
    expect(tone(), AppTone.available);
    s.cachedRuns = true;
    s.cachedReleases = true;
    s.checked = DateTime.now().subtract(const Duration(days: 2));
    expect(tone(), AppTone.neutral);
    s.cachedRuns = false;
    s.cachedReleases = false;
    s.releases = [];
    s.recentRuns = [buildRun(10, 'Android dev release', 'cancelled'), failed];
    expect(tone(), AppTone.neutral);
  });

  testWidgets(
    'Android developer branch survives offline Library to details and back',
    (t) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final lib = (await t.runAsync(
        () => library(device: AndroidTestDevice()),
      ))!;
      addTearDown(lib.dispose);
      final p = lib.projects.firstWhere((p) => p.id == 'tipstroke');
      final s = lib.states[p.id]!;
      await lib.rememberChannel(p, true);
      s.releases = [];
      s.checked = DateTime.now().subtract(const Duration(minutes: 4));
      s.cachedRuns = true;
      s.cachedReleases = true;
      s.buildError = 'Offline';
      s.recentRuns = [
        buildRun(20, 'Shared editor and Apple checks', 'failure'),
        buildRun(18, 'Android CI', 'queued', branch: 'ci/shared-popup-session'),
      ];
      s.buildDetails[18] = BuildDetails(jobs: []);
      expect(AppStatus.resolve(lib, p, false).tone, AppTone.neutral);
      await t.pumpWidget(CoreApp(library: lib));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).first, 'TipStroke');
      await t.pumpAndSettle();
      void checkRow() {
        final signal = t.widget<AppRow>(find.byType(AppRow).first).signal!;
        expect(signal.tone, AppTone.building);
        expect(signal.run?.id, 18);
        expect(signal.label, contains('Last synced'));
      }

      checkRow();
      await t.tap(find.text('TipStroke').last);
      await t.pump();
      await t.pump(const Duration(milliseconds: 450));
      expect(find.byKey(const ValueKey(18)), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      checkRow();
      s.recentRuns = [
        BuildRun({
          ...buildRun(
            19,
            'Android CI',
            'success',
            branch: 'ci/shared-popup-session',
          ).json,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        }),
      ];
      expect(AppStatus.resolve(lib, p, true).awaiting, isTrue);
      expect(AppStatus.resolve(lib, p, true).tone, AppTone.neutral);
      final trace = lib.projects.firstWhere((p) => p.id == 'trace');
      final ts = lib.states[trace.id]!;
      ts.recentRuns = [
        buildRun(23, 'Quality', 'failure'),
        buildRun(22, 'Android', 'queued'),
        buildRun(
          21,
          'Android history lab',
          'success',
          branch: 'qa/restore-dev114',
        ),
      ];
      expect(AppStatus.resolve(lib, trace, true).run?.id, 22);
    },
  );
}
