import 'dart:async';

import 'package:core_app/data/github.dart';
import 'package:core_app/data/library.dart';
import 'package:core_app/domain/project.dart';
import 'package:core_app/platform/device.dart';
import 'package:core_app/ui/library_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _project = Project(
  id: 'sample',
  name: 'Sample',
  description: '',
  repository: 'owner/sample',
  packageId: 'dev.sample',
  devPackageId: 'dev.sample.preview',
);
const _dev = 'sample.dev';
const _stable = 'sample.stable';
const _job = 'original-job';
const _api = 'https://api.github.com/repos/owner/sample/releases/assets/123';
const _signed = 'https://release-assets.githubusercontent.com/current';
final _digest = 'sha256:${'a' * 64}';

Map<String, dynamic> _partial(String recovery) => {
  'phase': 'downloading',
  'transferId': _job,
  'releaseTag': 'dev',
  'targetDigest': _digest,
  'progress': 0.35,
  'assetApi': _api,
  'offline': recovery == 'offline',
  'recovery': recovery,
  if (recovery == 'refresh') ...{'job': _job, 'api': _api},
};

class _Phone extends Device {
  @override
  bool get android => true;

  @override
  bool get linux => false;

  @override
  bool get windows => false;

  final rows = <String, Map<String, dynamic>>{};
  final calls = <MethodCall>[];
  String? failOnce;
  final renewed = Completer<void>();

  Iterable<MethodCall> actions(String method) =>
      calls.where((call) => call.method == method);

  Iterable<MethodCall> get installations => actions('install');

  Future<Object?> handle(MethodCall call) async {
    calls.add(call);
    if (call.method == 'installedDigest') {
      expect(call.arguments['package'], _project.devPackageId);
      return 'sha256:${'b' * 64}';
    }
    final id = call.arguments['id'] as String;
    switch (call.method) {
      case 'status':
        if (id == failOnce) {
          failOnce = null;
          throw PlatformException(code: 'temporary');
        }
        return {
          if (id == _dev) ...{
            'version': '1.0.0',
            'identity': 'dev.sample.preview:1:12345',
          },
          'phase': 'none',
          ...?rows[id],
        };
      case 'download':
        rows[id] = _partial('offline');
        return _job;
      case 'resumeDownload':
        rows[id] = _partial('retrying');
      case 'cancel':
        rows.remove(id);
      case 'install':
        break;
      case 'renewDownload':
        if (!renewed.isCompleted) renewed.complete();
      default:
        fail('Unexpected Android operation: ${call.method}');
    }
    return null;
  }
}

Future<Library> _library(_Phone phone, {MockClient? client}) async {
  SharedPreferences.setMockInitialValues({});
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(Device.channel, phone.handle);
  addTearDown(() => messenger.setMockMethodCallHandler(Device.channel, null));
  final lib = Library(
    preferences: await SharedPreferences.getInstance(),
    device: phone,
    github: GitHub(
      client: client ?? MockClient((r) async => http.Response('', 503)),
    ),
  )..projects = [_project];
  lib.states[_project.id] = ProjectState();
  addTearDown(lib.dispose);
  return lib;
}

Future<void> _beginAutomatic(Library lib) async {
  // Exercise the normal cached release selection, including the channel-specific
  // package and real pending-install bookkeeping, without a metadata request.
  lib.states[_project.id]!.releases = [
    Release({
      'tag_name': 'dev',
      'name': 'Sample 2.0.0-dev.1',
      'prerelease': true,
      'assets': [
        {
          'id': 123,
          'name': 'Sample-universal.apk',
          'url': _api,
          'browser_download_url':
              'https://github.com/owner/sample/releases/download/dev/Sample-universal.apk',
          'size': 1000,
          'digest': _digest,
        },
      ],
    }),
  ];
  await lib.preferences.setInt(
    'refresh.attempt.v1.sample',
    DateTime.now().millisecondsSinceEpoch,
  );
  await lib.pollDevice();
  await lib.setAutoUpdate(_project, true, true);
  expect(lib.downloads[_dev]?['progress'], 0.35);
  expect(lib.preferences.getBool('autoUpdate.pending.$_dev'), isTrue);
  expect(lib.preferences.getString('autoUpdate.job.$_dev'), _job);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('reconnect renews the same asset beyond three link outages', () async {
    final phone = _Phone()..rows[_dev] = _partial('refresh');
    var requests = 0;
    final lib = await _library(
      phone,
      client: MockClient((request) async {
        expect(request.url.toString(), _api);
        if (++requests <= 4) throw http.ClientException('offline');
        return http.Response('', 302, headers: {'location': _signed});
      }),
    );
    lib.github.token = 'fixture';
    for (var i = 0; i < 4; i++) {
      await lib.pollDevice();
      await Future<void>.delayed(Duration.zero);
      await lib.pollDevice();
      expect(requests, i + 1);
      phone.rows[_dev] = _partial('offline');
      await lib.pollDevice();
      phone.rows[_dev] = _partial('refresh');
    }
    await lib.pollDevice();
    await phone.renewed.future.timeout(const Duration(seconds: 2));
    expect(requests, 5);
    expect(phone.actions('renewDownload').single.arguments, {
      'id': _dev,
      'job': _job,
      'url': _signed,
    });
    expect(phone.actions('download'), isEmpty);
  });

  testWidgets('returning to the library re-polls a 35% offline transfer', (
    t,
  ) async {
    final phone = _Phone()..rows[_dev] = _partial('offline');
    final lib = await _library(phone);
    await lib.pollDevice();
    await t.pumpWidget(MaterialApp(home: LibraryScreen(library: lib)));
    expect(find.textContaining('Waiting for internet · 35%'), findsOneWidget);

    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    phone.rows[_dev] = _partial('retrying');
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pump();
    await t.pump();
    expect(find.textContaining('Waiting to retry · 35%'), findsOneWidget);
    expect(lib.downloads[_dev]?['transferId'], _job);
    expect(phone.actions('download'), isEmpty);
    expect(phone.actions('resumeDownload'), isEmpty);
    await t.pumpWidget(const SizedBox.shrink());
  });

  test(
    'paused recovery resumes only the selected job and retains its checkpoint',
    () async {
      final phone = _Phone()
        ..rows[_stable] = {'phase': 'failed'}
        ..rows[_dev] = _partial('paused');
      final lib = await _library(phone);
      await lib.pollDevice();
      expect(lib.transfer(_project)?['transferId'], _job);
      await lib.resumeDownload(_dev);
      await lib.pollDevice();
      final call = phone.actions('resumeDownload').single;
      expect(call.arguments['id'], _dev);
      expect(call.arguments['job'], _job);
      expect(lib.downloads[_dev]?['progress'], 0.35);
      expect(lib.downloads[_dev]?['targetDigest'], _digest);
      expect(lib.downloads[_stable]?['phase'], 'failed');
      expect(phone.actions('download'), isEmpty);
      expect(phone.actions('cancel'), isEmpty);
    },
  );

  test(
    'a transient Stable status error does not hide the next Development job',
    () async {
      final phone = _Phone()
        ..failOnce = _stable
        ..rows[_dev] = _partial('offline');
      final lib = await _library(phone);
      await lib.pollDevice();
      expect(lib.downloads[_dev]?['progress'], 0.35);
      expect(
        phone
            .actions('status')
            .where((call) => call.arguments['id'] == _dev)
            .first
            .arguments['package'],
        _project.devPackageId,
      );
      phone.rows[_dev]!['progress'] = 0.73;
      await lib.pollDevice();
      expect(lib.downloads[_stable]?['phase'], 'none');
      expect(lib.downloads[_dev]?['progress'], 0.73);
    },
  );

  test(
    'repeated polls share one signed URL request for the exact private asset',
    () async {
      final phone = _Phone()..rows[_dev] = _partial('refresh');
      final response = Completer<http.Response>();
      final started = Completer<void>();
      final requests = <http.Request>[];
      final lib = await _library(
        phone,
        client: MockClient((request) {
          requests.add(request);
          if (!started.isCompleted) started.complete();
          return response.future;
        }),
      );
      lib.github.token = 'fixture';
      final pending = lib.pollDevice();
      await started.future.timeout(const Duration(seconds: 2));
      await lib.pollDevice();
      await lib.pollDevice();
      expect(requests.single.url.toString(), _api);
      expect(requests.single.followRedirects, isFalse);
      expect(requests.single.headers['Accept'], 'application/octet-stream');
      expect(phone.actions('renewDownload'), isEmpty);

      response.complete(http.Response('', 302, headers: {'location': _signed}));
      await pending;
      await phone.renewed.future.timeout(const Duration(seconds: 2));
      expect(phone.actions('renewDownload').single.arguments, {
        'id': _dev,
        'job': _job,
        'url': _signed,
      });
      expect(lib.downloads[_dev]?['progress'], 0.35);
      expect(phone.actions('download'), isEmpty);
    },
  );

  test(
    'an interrupted automatic update asks Android exactly once when ready',
    () async {
      final phone = _Phone();
      final lib = await _library(phone);
      await _beginAutomatic(lib);
      phone.rows[_dev] = _partial('retrying');
      await lib.pollDevice();
      expect(phone.installations, isEmpty);
      phone.rows[_dev] = {
        'phase': 'ready',
        'transferId': _job,
        'targetDigest': _digest,
        'releaseTag': 'dev',
      };
      await lib.pollDevice();
      await lib.pollDevice();
      expect(
        phone.actions('download').single.arguments['package'],
        _project.devPackageId,
      );
      expect(phone.installations.single.arguments['id'], _dev);
      expect(phone.installations.single.arguments['job'], _job);
    },
  );

  test(
    'cancelling a partial auto-update cannot authorize a later manual job',
    () async {
      final phone = _Phone();
      final lib = await _library(phone);
      await _beginAutomatic(lib);
      await lib.cancelDownload(_dev);
      await lib.pollDevice();
      expect(phone.actions('cancel').single.arguments['id'], _dev);
      expect(
        lib.preferences.getBool('autoUpdate.pending.$_dev'),
        isNot(isTrue),
      );
      expect(lib.preferences.getString('autoUpdate.job.$_dev'), isNull);
      expect(lib.downloads[_dev]?['phase'], 'none');
      // Even the identical APK may be chosen manually after cancellation.
      phone.rows[_dev] = {
        'phase': 'ready',
        'transferId': 'new-job',
        'targetDigest': _digest,
        'releaseTag': 'dev',
      };
      await lib.pollDevice();
      await lib.pollDevice();
      expect(phone.installations, isEmpty);
      expect(lib.downloads[_dev]?['transferId'], 'new-job');
    },
  );

  test(
    'a late signed redirect is discarded after account replacement',
    () async {
      final phone = _Phone()..rows[_dev] = _partial('refresh');
      final pending = Completer<http.Response>();
      final started = Completer<void>();
      final lib = await _library(
        phone,
        client: MockClient((request) {
          started.complete();
          return pending.future;
        }),
      );
      lib.github.token = 'first-fixture';
      await lib.pollDevice();
      await started.future.timeout(const Duration(seconds: 2));
      lib.github.token = 'changed-fixture';
      pending.complete(http.Response('', 302, headers: {'location': _signed}));
      await Future<void>.delayed(Duration.zero);
      expect(phone.actions('renewDownload'), isEmpty);
      expect(phone.installations, isEmpty);
      expect(lib.downloads[_dev]?['progress'], 0.35);
    },
  );

  test(
    'an unsolicited job at the same rolling tag never inherits automatic approval',
    () async {
      final phone = _Phone();
      final lib = await _library(phone);
      await _beginAutomatic(lib);
      phone.rows[_dev] = {
        'phase': 'ready',
        'transferId': 'replacement',
        'targetDigest': _digest,
        'releaseTag': 'dev',
      };
      await lib.pollDevice();
      await lib.pollDevice();
      expect(phone.installations, isEmpty);
      expect(lib.preferences.getString('autoUpdate.job.$_dev'), isNull);
    },
  );

  test(
    'checksum failure ends the automatic request until a new explicit download',
    () async {
      final phone = _Phone();
      final lib = await _library(phone);
      await _beginAutomatic(lib);
      phone.rows[_dev] = {..._partial('retrying'), 'phase': 'failed'};
      await lib.pollDevice();
      await lib.resumeDownload(_dev);
      await lib.pollDevice();
      expect(phone.actions('resumeDownload'), isEmpty);
      expect(phone.actions('download'), hasLength(1));
      expect(phone.installations, isEmpty);
      expect(lib.preferences.getString('autoUpdate.job.$_dev'), isNull);
    },
  );
}
