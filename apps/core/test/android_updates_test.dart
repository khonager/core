import 'dart:convert';

import 'package:core_app/data/android_updates.dart';
import 'package:core_app/data/github.dart';
import 'package:core_app/data/library.dart';
import 'package:core_app/data/update_queue.dart';
import 'package:core_app/domain/project.dart';
import 'package:core_app/platform/device.dart';
import 'package:core_app/main.dart' show CoreApp;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

const app = Project(
  id: 'sample',
  name: 'Sample',
  description: '',
  repository: 'owner/sample',
  packageId: 'sample.app',
  devPackageId: 'sample.beta',
);
const core = Project(
  id: 'core',
  name: 'Core',
  description: '',
  repository: 'khonager/core',
  packageId: 'dev.khonager.core.dev',
);
final digest = 'sha256:${'a' * 64}';
final previous = 'sha256:${'b' * 64}';

Release release(
  Project project, {
  String version = '2.0.0',
  bool dev = false,
  int id = 45,
  String name = 'Sample-universal.apk',
}) {
  final tag = dev ? 'dev' : 'v$version';
  return Release({
    'tag_name': tag,
    'html_url': '${project.githubUrl}/releases/tag/$tag',
    'published_at': '2026-12-10T12:00:00Z',
    'body': '',
    'name': '${project.name} $version',
    'prerelease': dev,
    'assets': [
      {
        'id': id,
        'name': name,
        'url':
            'https://api.github.com/repos/${project.repository}/releases/assets/$id',
        'browser_download_url':
            '${project.githubUrl}/releases/download/$tag/$name',
        'size': 1024,
        'digest': digest,
      },
    ],
  });
}

class _Phone extends Device {
  @override
  bool get android => true;
  @override
  bool get linux => false;

  final versions = <String, String>{'sample.app': '1.0.0'};
  final transfers = <String, Map<String, dynamic>>{};
  final actions = <MethodCall>[];
  String? error;
  String afterDownload = 'ready';
  String afterInstall = 'success';
  String installedHash = digest;

  Iterable<MethodCall> calls(String name) =>
      actions.where((c) => c.method == name);

  Future<Object?> handle(MethodCall call) async {
    actions.add(call);
    final a = call.arguments as Map;
    final key = a['id'] as String?;
    final pkg = a['package'] as String?;
    final version = versions[pkg];
    switch (call.method) {
      case 'status':
        return {
          'phase': 'none',
          if (version != null) ...{
            'version': version,
            'identity': '$pkg:$version',
          },
          ...?transfers[key],
        };
      case 'download':
        transfers[key!] = {
          'phase': afterDownload,
          'progress': 0.25,
          'transferId': 'job-$key',
          'assetApi': a['api'],
          'targetDigest': a['digest'],
          'releaseTag': a['releaseTag'],
        };
        return 'job-$key';
      case 'resumeDownload':
        transfers[key]!['phase'] = 'ready';
      case 'install':
        if (error != null) throw PlatformException(code: error!);
        if (afterInstall == 'success') {
          versions['sample.app'] = '2.0.0';
        } else if (afterInstall == 'waiting') {
          transfers[key]!.addAll({
            'phase': 'installing',
            'installStep': 'waiting',
          });
        } else {
          transfers[key]!['installError'] = 'Installation cancelled.';
        }
      case 'installedDigest':
        return version == '2.0.0' ? installedHash : previous;
      case 'retireInstalled':
        transfers.remove(key);
        return true;
      case 'cancel':
        transfers.remove(key);
      default:
        fail('Unexpected Android operation ${call.method}');
    }
    return null;
  }
}

void main() {
  const second = Project(
    id: 'second',
    name: 'Second',
    description: '',
    repository: 'owner/second',
    packageId: 'second.app',
  );
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  late _Phone phone;
  late Library library;
  late UpdateQueue queue;
  late List<Uri> requests;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    phone = _Phone();
    requests = [];
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      Device.channel,
      phone.handle,
    );
    library = Library(
      preferences: await SharedPreferences.getInstance(),
      device: phone,
      github: GitHub(
        client: MockClient((req) async {
          requests.add(req.url);
          return http.Response(
            jsonEncode(
              req.url.path.endsWith('/second/releases')
                  ? [release(second, id: 46).json]
                  : req.url.path.endsWith('/commits')
                  ? []
                  : req.url.path.endsWith('/releases')
                  ? [release(app).json]
                  : {'workflow_runs': []},
            ),
            200,
          );
        }),
      ),
    )..projects = [app, core];
    library.states[app.id] = ProjectState()..releases = [release(app)];
    library.states[core.id] = ProjectState()
      ..releases = [release(core, version: '0.1.0-dev.80', dev: true)];
    queue = UpdateQueue(AndroidUpdates(library), (_, _, _) async => false);
  });

  tearDown(() {
    queue.dispose();
    library.dispose();
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      Device.channel,
      null,
    );
  });

  test(
    'fresh Updates discovery schedules only opted-in installed apps once',
    () async {
      phone.afterDownload = 'downloading';
      await library.preferences.setBool('autoUpdate.sample.stable', true);
      await queue.scan();
      expect(phone.calls('download'), hasLength(1));
      await queue.scan();
      await library.checkEnabledUpdates();
      expect(phone.calls('download'), hasLength(1));
      expect(phone.calls('install'), isEmpty);
    },
  );
  test(
    'foreground check joins concurrent calls and respects disabled, absent and paused',
    () async {
      phone.afterDownload = 'downloading';
      await library.pollDevice();
      await library.checkEnabledUpdates();
      expect(requests, isEmpty);
      await library.preferences.setBool('autoUpdate.sample.stable', true);
      await library.preferences.setBool('autoUpdate.core.dev', true);
      library.autoForeground = false;
      await library.checkEnabledUpdates();
      expect(requests, isEmpty);
      library.autoForeground = true;
      await Future.wait([
        library.checkEnabledUpdates(),
        library.checkEnabledUpdates(),
      ]);
      expect(requests.single.path, '/repos/owner/sample/releases');
      expect(phone.calls('download'), hasLength(1));
      await library.cancelDownload('sample.stable');
      await library.checkEnabledUpdates();
      await queue.scan();
      expect(phone.calls('download'), hasLength(1));
    },
  );

  test(
    'refresh only queries installed packages and never downloads on render',
    () async {
      await queue.scan();
      expect(queue.rows.single.item.title, 'Sample');
      expect(requests.single.path, '/repos/owner/sample/releases');
      expect(library.states[app.id]!.checked, isNull);
      await library.refreshProject(app);
      expect(requests.last.path, '/repos/owner/sample/actions/runs');
      expect(library.states[app.id]!.checked, isNotNull);
      expect(phone.calls('download'), isEmpty);
      expect(phone.calls('install'), isEmpty);
      phone.versions.clear();
      await queue.scan(refresh: false);
      expect(queue.rows, isEmpty);
    },
  );

  test(
    'explicit channel wins. Only newer matching packages and ABIs qualify',
    () async {
      phone.versions['sample.beta'] = '1.1.0-dev.9';
      phone.versions[core.packageId!] = '0.1.0-dev.79';
      library.states[app.id]!.releases = [
        release(app, dev: true, version: '1.1.0-dev.10'),
        release(app, dev: true, version: '1.1.0-dev.8'),
        release(
          app,
          dev: true,
          version: '1.1.0-dev.15',
          name: 'sample-arm64-v8a.apk',
        ),
        release(app, version: '0.9.0'),
      ];
      await library.rememberChannel(app, true);
      await queue.scan(refresh: false);
      expect(queue.rows.map((r) => r.item.version), [
        '1.1.0-dev.10',
        '0.1.0-dev.80',
      ]);
      expect(queue.rows.last.item.self, isTrue);
      await library.rememberChannel(app, false);
      await library.rememberChannel(core, false);
      await queue.scan(refresh: false);
      expect(queue.rows, isEmpty);
    },
  );

  test(
    'refuses a changed rolling asset, channel or installed identity before dispatch',
    () async {
      await library.rememberChannel(app, true);
      phone.versions['sample.beta'] = '1.0.0';
      final state = library.states[app.id]!;
      state.releases = [release(app, dev: true)];
      await queue.scan(refresh: false);
      state.releases = [release(app, dev: true, id: 23)];
      await queue.start();
      expect(queue.rows.single.stage, UpdateStage.failed);
      await queue.scan(refresh: false);
      await library.rememberChannel(app, false);
      await queue.start();
      expect(queue.rows.single.stage, UpdateStage.failed);
      await library.rememberChannel(app, true);
      phone.versions.remove('sample.beta');
      await queue.start();
      expect(phone.calls('download'), isEmpty);
      expect(phone.calls('install'), isEmpty);
    },
  );

  test(
    'verified transfer is passed to native installer exactly once, then reconciled',
    () async {
      await queue.scan(refresh: false);
      await Future.wait([queue.start(), queue.start()]);
      expect(queue.rows.single.stage, UpdateStage.done);
      final download = phone.calls('download').single.arguments as Map;
      expect(download['package'], 'sample.app');
      expect(download['size'], 1024);
      expect(download['digest'], digest);
      expect(download['api'], release(app).apks.single['url']);
      expect(phone.calls('install').single.arguments, {
        'id': 'sample.stable',
        'job': 'job-sample.stable',
      });
      await queue.scan(refresh: false);
      expect(queue.rows, isEmpty);
    },
  );

  test(
    'progress and cancel preserve installed app. Retry resumes an exact paused transfer',
    () async {
      phone.afterDownload = 'downloading';
      await queue.scan(refresh: false);
      void cancel() {
        if (queue.active?.progress == 0.25 && queue.current!.canCancel) {
          queue.cancel(queue.active!);
        }
      }

      queue.addListener(cancel);
      await queue.start();
      queue.removeListener(cancel);
      expect(queue.rows.single.stage, UpdateStage.cancelled);
      expect(phone.calls('cancel'), hasLength(1));
      expect(phone.calls('install'), isEmpty);
      expect(phone.versions['sample.app'], '1.0.0');
      phone.transfers['sample.stable'] = {
        'phase': 'downloading',
        'transferId': 'resumable',
        'targetDigest': digest,
        'assetApi': release(app).apks.single['url'],
        'releaseTag': 'v2.0.0',
        'recovery': 'paused',
      };
      await queue.start();
      expect(queue.rows.single.stage, UpdateStage.done);
      expect(phone.calls('download'), hasLength(1));
      expect(
        phone.calls('resumeDownload').single.arguments['job'],
        'resumable',
      );
      expect(phone.calls('install').single.arguments['job'], 'resumable');
    },
  );

  test(
    'signer rejection and denied OS prompt require explicit retry and defer Core',
    () async {
      phone.versions[core.packageId!] = '0.1.0-dev.79';
      phone.error = 'signing';
      await queue.scan(refresh: false);
      await queue.start();
      expect(queue.rows.first.stage, UpdateStage.failed);
      expect(queue.rows.last.stage, UpdateStage.ready);
      expect(phone.calls('install'), hasLength(1));
      expect(phone.calls('uninstall'), isEmpty);
      phone.error = null;
      phone.afterInstall = 'denied';
      await queue.start(queue.rows.first);
      expect(queue.rows.first.stage, UpdateStage.failed);
      expect(phone.calls('install'), hasLength(2));
      expect(phone.calls('download'), hasLength(1));
      expect(phone.versions['sample.app'], '1.0.0');
      await queue.scan(refresh: false);
      expect(queue.rows.last.eligible, isFalse);
    },
  );

  test(
    'matching version alone is not proof the approved APK was installed',
    () async {
      phone.installedHash = previous;
      await queue.scan(refresh: false);
      await queue.start();
      expect(queue.rows.single.stage, UpdateStage.failed);
      expect(phone.calls('retireInstalled'), isEmpty);
      expect(phone.calls('install'), hasLength(1));
    },
  );

  testWidgets('automatic APK progress follows Updates to detail and back', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(360, 740));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const key = 'sample.stable';
    phone.transfers[key] = {
      'phase': 'downloading',
      'progress': .28,
      'transferId': 'existing',
      'targetDigest': digest,
      'assetApi': release(app).apks.single['url'],
      'releaseTag': 'v2.0.0',
    };
    await library.preferences.setBool('autoUpdate.$key', true);
    await library.preferences.setBool('autoUpdate.pending.$key', true);
    await library.preferences.setString('autoUpdate.job.$key', 'existing');
    await library.pollDevice(statusOnly: true);
    await tester.pumpWidget(CoreApp(library: library));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Updates'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Downloading · 28%'), findsOneWidget);
    expect(find.text('Finish the current update in Android.'), findsNothing);
    final before = requests.length;
    await tester.tap(find.text('Sample').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('Downloading · 28%'), findsWidgets);
    phone.transfers[key] = {
      ...phone.transfers[key]!,
      'progress': .53,
      'recovery': 'offline',
    };
    await library.pollDevice(statusOnly: true);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Offline · Waiting for internet · 53%'),
      findsOneWidget,
    );
    expect(requests.length, before);
    await tester.tap(find.text('Cancel').last);
    await tester.pumpAndSettle();
    expect(phone.calls('cancel'), hasLength(1));
    expect(phone.calls('download'), isEmpty);
    expect(phone.calls('install'), isEmpty);
  });
  test(
    'Development transfer cannot attach to a different asset or channel',
    () async {
      phone.versions['sample.beta'] = '1.0.0';
      final target = release(app, dev: true, version: '2.0.0-dev.2', id: 67);
      library.states[app.id]!.releases = [target, release(app)];
      await library.preferences.setBool('release.development.sample', true);
      const key = 'sample.dev';
      phone.transfers[key] = {
        'phase': 'downloading',
        'progress': .28,
        'transferId': 'existing',
        'targetDigest': digest,
        'assetApi': target.apks.single['url'],
        'releaseTag': 'dev',
      };
      await queue.scan(refresh: false);
      final source = queue.source as AndroidUpdates;
      final item = queue.rows.single.item;
      expect(item.development, isTrue);
      expect(source.live(item)?.transfer.progress, .28);
      phone.transfers[key]!['targetDigest'] = 'sha256:${'c' * 64}';
      await library.pollDevice(statusOnly: true);
      expect(source.live(item), isNull);
      phone.transfers['sample.stable'] = phone.transfers.remove(key)!
        ..['targetDigest'] = digest;
      await library.pollDevice(statusOnly: true);
      expect(source.live(item), isNull);
      expect(phone.calls('download'), isEmpty);
    },
  );
  test(
    'an existing automatic job is not dispatched by opening Updates',
    () async {
      phone.transfers['sample.stable'] = {
        'phase': 'ready',
        'transferId': 'existing',
        'targetDigest': digest,
        'assetApi': release(app).apks.single['url'],
        'releaseTag': 'v2.0.0',
      };
      await library.preferences.setBool('autoUpdate.sample.stable', true);
      await library.preferences.setBool(
        'autoUpdate.pending.sample.stable',
        true,
      );
      await library.preferences.setString(
        'autoUpdate.job.sample.stable',
        'existing',
      );
      await queue.scan();
      expect(queue.rows.single.eligible, isFalse);
      expect(phone.calls('install'), isEmpty);
      await library.pollDevice();
      expect(phone.calls('install').single.arguments['job'], 'existing');
    },
  );

  test(
    'pending OS review waits without a second prompt and checks installed APK',
    () async {
      phone.afterInstall = 'waiting';
      var waiting = false;
      await queue.scan(refresh: false);
      queue.addListener(() {
        if (queue.active?.message == 'Confirm installation in Android') {
          waiting = true;
          expect(queue.current?.canCancel, isFalse);
          phone.versions['sample.app'] = '2.0.0';
        }
      });
      await queue.start();
      expect(waiting, isTrue);
      expect(queue.rows.single.stage, UpdateStage.done);
      expect(phone.calls('install'), hasLength(1));
      expect(phone.calls('retireInstalled'), hasLength(1));
    },
  );

  testWidgets(
    'phone Updates view retries the verified download after Android denial',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 740));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      phone.afterInstall = 'denied';
      await tester.pumpWidget(CoreApp(library: library));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Updates'));
      await tester.pumpAndSettle();
      expect(find.text('Sample'), findsOneWidget);
      expect(find.text('Update all'), findsOneWidget);
      await tester.tap(find.text('Update'));
      await tester.pumpAndSettle();
      expect(find.text('Retry'), findsOneWidget);
      expect(phone.calls('install'), hasLength(1));
      phone.afterInstall = 'success';
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('Sample'), findsNothing);
      expect(phone.calls('install'), hasLength(2));
      expect(phone.calls('download'), hasLength(1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Library and Updates resume together after an external install', (
    tester,
  ) async {
    library.projects = [core, app];
    await tester.pumpWidget(CoreApp(library: library));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Updates'));
    await tester.pumpAndSettle();
    expect(find.text('Update'), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    phone.versions['sample.app'] = '2.0.0';
    final polling = library.pollDevice();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    await polling;
    expect(find.text('Update'), findsNothing);
    expect(phone.calls('install'), isEmpty);
    expect(requests, hasLength(1));
  });

  // Exercise navigation above the production Android controller. Only the
  // remote metadata and native channel are doubles in this fixture.
  Future<void> press(WidgetTester t, Finder button) async {
    expect(button, findsOneWidget);
    await t.ensureVisible(button);
    await t.tap(button);
    await t.pumpAndSettle();
  }

  Future<void> systemBack(WidgetTester t) async {
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('Stop updates?'), findsNothing);
    expect(phone.calls('cancel'), isEmpty);
  }

  void checkTransfer(String key, int percent) {
    expect(library.downloads[key]?['transferId'], 'job-$key');
    expect(phone.transfers[key]?['transferId'], 'job-$key');
    expect(find.textContaining('$percent%'), findsWidgets);
    expect(phone.calls('download'), hasLength(1));
    expect(phone.calls('resumeDownload'), isEmpty);
    expect(phone.calls('install'), isEmpty);
    expect(phone.calls('cancel'), isEmpty);
  }

  Future<void> cancelTransfer(WidgetTester t, String key) async {
    await press(t, find.textContaining(RegExp(r'^Cancel( download)?$')));
    await t.pump(const Duration(seconds: 2));
    await t.pumpAndSettle();
    expect(phone.calls('cancel').single.arguments, {'id': key});
    expect(phone.transfers, isEmpty);
    expect(phone.calls('download'), hasLength(1));
    expect(phone.calls('install'), isEmpty);
    expect(phone.versions['sample.app'], '1.0.0');
    expect(t.takeException(), isNull);
  }

  for (final width in [360.0, 1120.0]) {
    for (final fromUpdates in [true, false]) {
      testWidgets('One Android job from ${fromUpdates ? 'Updates' : 'Details'} '
          'survives Back and can be cancelled from the other view at $width', (
        t,
      ) async {
        await t.binding.setSurfaceSize(Size(width, 800));
        addTearDown(() => t.binding.setSurfaceSize(null));
        phone.afterDownload = 'downloading';
        const key = 'sample.stable';
        await library.pollDevice(statusOnly: true);
        await t.pumpWidget(CoreApp(library: library));
        await t.pumpAndSettle();
        await press(t, find.text(fromUpdates ? 'Updates' : 'Sample'));
        await press(t, find.textContaining(RegExp(r'^(Upgrade|Update)$')));
        checkTransfer(key, 25);

        // Wide Details is embedded. Its navigation bar stays visible.
        if (fromUpdates && width >= 900) {
          await press(t, find.text('Library'));
          expect(phone.calls('cancel'), isEmpty);
        } else if (fromUpdates || width < 900) {
          await systemBack(t);
        }
        await press(t, find.text(fromUpdates ? 'Sample' : 'Updates'));
        checkTransfer(key, 25);
        phone.transfers[key]!['progress'] = .5;
        await library.pollDevice();
        await t.pump(const Duration(seconds: 2));
        await t.pumpAndSettle();
        checkTransfer(key, 50);
        final job = library.updates!.current;
        expect(job, isNotNull);
        if (!fromUpdates) {
          await press(t, find.text('Library'));
          await press(t, find.text('Updates'));
          expect(library.updates!.current, same(job));
          checkTransfer(key, 50);
        }
        await cancelTransfer(t, key);
        expect(find.text('Cancelled'), findsOneWidget);
      });
    }
  }

  testWidgets(
    'Update all continues after Back and reopens on the next native job',
    (t) async {
      await t.binding.setSurfaceSize(const Size(360, 800));
      addTearDown(() => t.binding.setSurfaceSize(null));
      library.projects = [app, second];
      library.states[second.id] = ProjectState()
        ..releases = [release(second, id: 46)];
      phone.versions['second.app'] = '1.0.0';
      phone.afterDownload = 'downloading';
      await t.pumpWidget(CoreApp(library: library));
      await t.pumpAndSettle();
      await press(t, find.text('Updates'));
      await press(t, find.text('Update all'));
      checkTransfer('sample.stable', 25);
      expect(find.text('Queued'), findsOneWidget);
      await systemBack(t);
      phone.transfers['sample.stable']!['phase'] = 'ready';
      await t.pump(const Duration(seconds: 2));
      await t.pumpAndSettle();
      await press(t, find.text('Updates'));
      expect(phone.calls('install').single.arguments, {
        'id': 'sample.stable',
        'job': 'job-sample.stable',
      });
      expect(phone.versions['sample.app'], '2.0.0');
      expect(phone.transfers.keys, ['second.stable']);
      expect(find.textContaining('25%'), findsWidgets);
      await press(t, find.text('Cancel'));
      await t.pump(const Duration(seconds: 2));
      await t.pumpAndSettle();
      expect(phone.calls('download').map((c) => c.arguments['id']), [
        'sample.stable',
        'second.stable',
      ]);
      expect(phone.calls('cancel').single.arguments, {'id': 'second.stable'});
      expect(phone.calls('install'), hasLength(1));
      expect(phone.versions['second.app'], '1.0.0');
      expect(t.takeException(), isNull);
    },
  );
}
