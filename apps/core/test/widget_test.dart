import 'dart:async';
import 'dart:convert';
import 'dart:io' show Directory, Platform;

import 'package:core_app/data/github.dart';
import 'package:core_app/data/library.dart';
import 'package:core_app/data/linux_download.dart';
import 'package:core_app/domain/game_delivery.dart';
import 'package:core_app/domain/project.dart';
import 'package:core_app/main.dart';
import 'package:core_app/platform/device.dart';
import 'package:core_app/platform/linux_store.dart';
import 'package:core_app/ui/details_screen.dart';
import 'package:core_app/ui/linux_home.dart';
import 'package:core_app/ui/library_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'github_test.dart' show release, run;

class _PreviousPreview extends LinuxStore {
  @override
  Future<Map<String, dynamic>?> installed(String id) async =>
      id == 'shadow-strike-arena'
      ? {'version': '0.4.0', 'dev': true, 'digest': 'sha256:${'0' * 64}'}
      : null;

  @override
  Future<bool> running(String id) async => false;
}

class TestDevice extends Device {
  final launchedPackages = <String>[];
  final openedUrls = <String>[];
  @override
  bool get android => false;
  @override
  Future<void> launchApp(String packageId) async {
    launchedPackages.add(packageId);
  }

  @override
  Future<void> install(String id) async {
    throw PlatformException(
      code: 'signing',
      message:
          'Android cannot update this app because the installed copy uses a different signing key.',
    );
  }

  @override
  Future<void> open(String url) async {
    openedUrls.add(url);
  }
}

class PreviewDevice extends AndroidTestDevice {
  @override
  Future<void> install(String id) async {
    throw PlatformException(code: 'signing', message: 'The keys differ.');
  }
}

class AndroidTestDevice extends TestDevice {
  final downloadedApks = <(String?, String)>[];
  final uninstalledPackages = <String>[];
  String? releaseTag;
  String? downloadedUrl, downloadedPackage;

  @override
  bool get android => true;
  @override
  bool get secureStorage => false;
  @override
  Future<List<String>> supportedAbis() async => ['arm64-v8a', 'armeabi-v7a'];
  @override
  Future<Map<String, dynamic>> status(String id, String? packageId) async => {
    'phase': id == 'trans.stable' && releaseTag != null ? 'ready' : 'none',
    if (id == 'trans.stable') 'version': '1.2.0',
    if (id == 'trans.stable') 'releaseTag': releaseTag,
  };
  @override
  Future<void> download(
    String id,
    String name,
    String url,
    String? packageId, {
    String? releaseTag,
    Map<String, dynamic>? asset,
  }) async {
    downloadedApks.add((releaseTag, name));
    downloadedPackage = packageId;
    downloadedUrl = url;
    this.releaseTag = releaseTag;
  }

  @override
  Future<void> install(String id) async {
    throw PlatformException(
      code: 'downgrade',
      message:
          'Uninstall the current version before installing this older version.',
      details: false,
    );
  }

  @override
  Future<void> uninstall(String packageId) async {
    uninstalledPackages.add(packageId);
  }
}

Future<Library> library({
  bool restart = false,
  bool offline = false,
  Device? device,
  List<Map<String, dynamic>>? stableCommits,
  Future<http.Response>? Function(Uri)? releaseResponse,
  http.Response Function(http.Request)? assetResponse,
}) async {
  if (restart) {
    SharedPreferences.resetStatic();
  } else {
    SharedPreferences.setMockInitialValues({});
  }
  final lib = Library(
    preferences: await SharedPreferences.getInstance(),
    device: device ?? TestDevice(),
    github: GitHub(
      client: MockClient((r) async {
        if (offline) throw Exception('offline');
        if (assetResponse != null && r.url.path.contains('/releases/assets/')) {
          return assetResponse(r);
        }
        if (r.url.path.endsWith('/releases/latest')) {
          return http.Response('{}', 404);
        }
        if (r.url.path.contains('/releases/tags/')) {
          return releaseResponse?.call(r.url) ?? http.Response('{}', 404);
        }
        if (r.url.path.endsWith('/releases')) {
          final response = releaseResponse?.call(r.url);
          if (response != null) return response;
          return http.Response(
            jsonEncode([
              release('v1.2.0', false, '2026-09-01')
                ..['body'] =
                    'A calmer way to get around.\n\n- Improved route search\n- Faster departures',
              release('v1.3.0-dev.4', true, '2026-09-02'),
            ]),
            200,
          );
        }
        if (r.url.path.endsWith('/commits')) {
          final development = r.url.queryParameters['sha'] != null;
          if (!development && stableCommits != null) {
            return http.Response(jsonEncode(stableCommits), 200);
          }
          return http.Response(
            jsonEncode([
              {
                'sha': development ? 'fedcba123456789' : 'abcdef123456789',
                'html_url':
                    'https://github.com/khonager/core/commit/${development ? 'fedcba123456789' : 'abcdef123456789'}',
                'commit': {
                  'message': development
                      ? 'Add development feature'
                      : 'Add a new feature\nMore details',
                  'committer': {'date': '2026-10-20T12:00:00Z'},
                },
              },
            ]),
            200,
          );
        }
        if (r.url.path.endsWith('/actions/runs/3/jobs') ||
            r.url.path.endsWith('/actions/runs/2/jobs')) {
          return http.Response(
            jsonEncode({
              'jobs': [
                {
                  'name': 'Build',
                  'started_at': '2026-10-20T10:00:00Z',
                  'completed_at': '2026-10-20T10:05:00Z',
                  'steps': [
                    {
                      'number': 1,
                      'name': 'Compile',
                      'status': 'completed',
                      'conclusion': 'success',
                      'started_at': '2026-10-20T10:00:00Z',
                      'completed_at': '2026-10-20T10:05:00Z',
                    },
                  ],
                },
              ],
            }),
            200,
          );
        }
        if (r.url.path.contains('/actions/workflows/')) {
          return http.Response(
            jsonEncode({
              'workflow_runs': [run(3, 1, 'success'), run(2, 1, 'success')],
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode({
            'workflow_runs': [
              run(3, 1, 'success')..['name'] = 'Core app',
              run(2, 1, 'success')..['head_sha'] = 'abcdef123456789',
            ],
          }),
          200,
        );
      }),
    ),
  );
  await lib.init();
  await lib.refresh();
  return lib;
}

void main() {
  testWidgets('Android library opens the private preview picker', (
    tester,
  ) async {
    final lib = (await tester.runAsync(
      () => library(device: AndroidTestDevice()),
    ))!;
    addTearDown(lib.dispose);
    final messenger = tester.binding.defaultBinaryMessenger;
    var opens = 0;
    messenger.setMockMethodCallHandler(Device.channel, (call) async {
      if (call.method == 'privatePreviews') opens++;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(Device.channel, null));
    await tester.pumpWidget(MaterialApp(home: LibraryScreen(library: lib)));
    await tester.tap(find.text('Private previews'));
    await tester.pump();
    expect(opens, 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Music Rumble opens the signed public APK only in Development', (
    tester,
  ) async {
    final metadata = {
      "name": "Music Rumble 0.2",
      "tag_name": "music-rumble-0.2.0",
      "draft": false,
      "prerelease": true,
      "target_commitish": "542dd38dfde76177643c54d28126a3a4af2caaa7",
      "html_url":
          "https://github.com/khonager/core/releases/tag/music-rumble-0.2.0",
      "published_at": "2026-12-26T05:11:21Z",
      "assets": [
        {
          "name": "MusicRumble-0.2-Android.apk",
          "digest":
              "sha256:62ddf57787d3fee5772c7826266760aa3991bf4eeae1699b0e68a33b394630ea",
          "id": 944588201,
          "size": 2695656,
          "state": "uploaded",
          "url":
              "https://api.github.com/repos/khonager/core/releases/assets/944588201",
          "browser_download_url":
              "https://github.com/khonager/core/releases/download/music-rumble-0.2.0/MusicRumble-0.2-Android.apk",
        },
      ],
    };
    final phone = PreviewDevice();
    final lib = (await tester.runAsync(
      () => library(
        device: phone,
        releaseResponse: (uri) =>
            uri.path.endsWith('/releases/tags/music-rumble-0.2.0')
            ? Future.value(http.Response(jsonEncode(metadata), 200))
            : null,
      ),
    ))!;
    addTearDown(lib.dispose);
    expect(lib.github.connected, isFalse);
    await tester.pumpWidget(CoreApp(library: lib));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'music rumble');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Music Rumble').last);
    await tester.pumpAndSettle();
    expect(find.text('Install'), findsNothing);
    await tester.tap(find.text('Development'));
    await tester.pumpAndSettle();
    expect(find.textContaining('0.4.0 uses'), findsNothing);
    await tester.ensureVisible(find.text('Install'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Install'));
    await tester.pumpAndSettle();
    expect(phone.downloadedPackage, 'dev.musicrumble');
    expect(phone.downloadedApks, [
      ('music-rumble-0.2.0', 'MusicRumble-0.2-Android.apk'),
    ]);
    expect(
      phone.downloadedUrl,
      'https://github.com/khonager/core/releases/download/music-rumble-0.2.0/MusicRumble-0.2-Android.apk?core_asset=944588201',
    );
    final project = lib.projects.singleWhere((p) => p.id == 'music-rumble');
    expect(project.linuxX64, isNull);
    expect(
      lib.downloadApks(
        Release({...metadata, 'target_commitish': '1' * 40}),
        project: project,
      ),
      isEmpty,
    );
    final asset = (metadata['assets'] as List).single as Map;
    asset['digest'] = 'sha256:${'0' * 64}';
    expect(lib.downloadApks(Release(metadata), project: project), isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'ShadowStrikeArena native preview uses the verified Development release only',
    (tester) async {
      const owner = 'khonager/ShadowStrikeArena';
      const web = 'https://github.com/$owner/releases';
      const tag = 'native-v0.4.0';
      const desktopTag = 'native-v0.4.1';
      const desktopSha = '94e7474d0999a413eb7e01aca8b0ef476524d7ef';
      const win = 'ShadowStrikeArena-0.4.1-Windows-x86_64.zip';
      const apk = 'ShadowStrikeArena-Android.apk';
      const mac = 'ShadowStrikeArena-macOS.zip';
      const linux = 'ShadowStrikeArena-0.4.1-Linux-x86_64.tar.gz';
      Map<String, dynamic> asset(
        String name,
        int id,
        int size,
        String digest, {
        String releaseTag = tag,
      }) => {
        'id': id,
        'state': 'uploaded',
        'name': name,
        'size': size,
        'digest': 'sha256:$digest',
        'url': 'https://api.github.com/repos/$owner/releases/assets/$id',
        'browser_download_url': '$web/download/$releaseTag/$name',
      };
      final native = asset(
        linux,
        945158912,
        37139300,
        '0a33b98eceb1eb1737c7b79a62512b5908b3d869d9f9437be068db2e4f8acc38',
        releaseTag: desktopTag,
      );
      final android = asset(
        apk,
        944471389,
        57909970,
        '73eea5cdaf0f11ccc1ec1bed5c21b543935741d73a7027e986ce295b34d6e551',
      );
      final metadata = {
        'tag_name': tag,
        'draft': false,
        'prerelease': true,
        'published_at': '2026-12-26T00:00:00Z',
        'html_url': '$web/tag/$tag',
        'assets': [
          android,
          asset(
            mac,
            944471171,
            66043302,
            '1535f8bfd420345283b756472dec999cba2e56fc46a5dd130fe0d52af0f32d7d',
          ),
        ],
      };
      final desktop = {
        'tag_name': desktopTag,
        'target_commitish': desktopSha,
        'draft': false,
        'prerelease': true,
        'published_at': '2026-12-26T07:43:47Z',
        'html_url': '$web/tag/$desktopTag',
        'assets': [
          native,
          asset(
            win,
            945158902,
            44294212,
            '0cc693b1f9152dc3ca2df4ff59d279910e7f3b7eecfbe71c56486080afab9b50',
            releaseTag: desktopTag,
          ),
        ],
      };
      final device = TestDevice();
      final lib = (await tester.runAsync(
        () => library(
          device: device,
          releaseResponse: (url) async =>
              http.Response(jsonEncode([desktop, metadata]), 200),
        ),
      ))!;
      addTearDown(lib.dispose);
      final project = lib.projects.singleWhere(
        (p) => p.id == 'shadow-strike-arena',
      );
      LinuxBuild? lookup(bool dev) => LinuxBuild.latest(
        project,
        [Release(desktop), Release(metadata)],
        dev,
        Directory('no-offline-build'),
      );
      expect(lookup(false), isNull);
      final found = lookup(true)!;
      expect(found.assetId, 945158912);
      expect(found.sha, desktopSha);
      expect(found.version, '0.4.1');
      for (final change in [
        {'id': 944471200},
        {'size': 37123140},
        {'digest': 'sha256:${'0' * 64}'},
        {'name': 'ShadowStrikeArena-0.4.0-Linux-x86_64.tar.gz'},
      ]) {
        final original = Map.of(native);
        native.addAll(change);
        expect(lookup(true), isNull);
        native.addAll(original);
      }
      desktop['target_commitish'] = '0' * 40;
      expect(lookup(true), isNull);
      desktop['target_commitish'] = desktopSha;

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: TargetPlatform.windows),
          home: DetailsScreen(project: project, library: lib),
        ),
      );
      await tester.pumpAndSettle();
      final download = find.text('Download for Windows x64');
      expect(download, findsNothing);
      await tester.tap(find.text('Development'));
      await tester.pumpAndSettle();
      expect(download, findsOneWidget);
      await tester.tap(download);
      await tester.pumpAndSettle();
      expect(device.openedUrls, ['$web/download/$desktopTag/$win']);
      expect(
        lib.versionSummary(project, true, platform: TargetPlatform.windows),
        'Latest 0.4.1',
      );
      expect(
        lib.versionSummary(project, true, platform: TargetPlatform.macOS),
        'Latest 0.4.0',
      );
      for (final platform in [TargetPlatform.macOS, TargetPlatform.iOS]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(platform: platform),
            home: DetailsScreen(project: project, library: lib),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Download APK'), findsNothing);
        expect(find.text('Open in TestFlight'), findsNothing);
        if (platform == TargetPlatform.macOS) {
          await tester.tap(find.text('Download for macOS'));
          await tester.pumpAndSettle();
          expect(device.openedUrls.last, '$web/download/$tag/$mac');
        } else {
          expect(find.textContaining('No verified build'), findsOneWidget);
        }
      }
      if (LinuxStore.supported) {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1;
        lib.github.token = 'test-only';
        await tester.pumpWidget(
          MaterialApp(
            home: GameLibrary(
              library: lib,
              projects: [project],
              store: _PreviousPreview(),
              offline: Directory('no-offline-build'),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('Installed  0.4.0'), findsOneWidget);
        expect(find.textContaining('Update to 0.4.1'), findsOneWidget);
        expect(find.text('Update'), findsOneWidget);
        expect(find.text('Play'), findsOneWidget);
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      }
      await tester.pumpWidget(const SizedBox.shrink());
      final phone = PreviewDevice();
      const signed =
          'https://release-assets.githubusercontent.com/private-test';
      final mobile = (await tester.runAsync(
        () => library(
          device: phone,
          releaseResponse: (url) async =>
              http.Response(jsonEncode([desktop, metadata]), 200),
          assetResponse: (r) {
            expect(r.headers['Authorization'], 'Bearer test-only');
            expect(
              r.url.toString(),
              'https://api.github.com/repos/$owner/releases/assets/944471389',
            );
            return http.Response('', 302, headers: {'location': signed});
          },
        ),
      ))!;
      addTearDown(mobile.dispose);
      mobile.github.token = 'test-only';
      final fighter = mobile.projects.singleWhere((p) => p.id == project.id);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: TargetPlatform.android),
          home: DetailsScreen(project: fighter, library: mobile),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Install'), findsNothing);
      await tester.tap(find.text('Development'));
      await tester.pumpAndSettle();
      expect(find.text('0.4.0'), findsOneWidget);
      expect(find.textContaining('0.4.1'), findsNothing);
      expect(mobile.versionSummary(fighter, true), 'Latest 0.4.0');
      expect(mobile.states[fighter.id]!.latest(true)?.tag, tag);
      expect(find.text('Automatic updates'), findsNothing);
      expect(find.textContaining('test-signed'), findsOneWidget);
      expect(find.textContaining('cannot update 0.2 or 0.3'), findsOneWidget);
      await tester.ensureVisible(find.text('Install'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Install'));
      await tester.pumpAndSettle();
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();
      expect(phone.downloadedApks, [(tag, apk)]);
      expect(phone.downloadedPackage, 'org.khonager.shadowstrikearena');
      expect(phone.downloadedUrl, signed);
      expect(mobile.prefersDevelopment(fighter), isTrue);
      mobile.downloads['shadow-strike-arena.dev'] = {
        'phase': 'ready',
        'releaseTag': tag,
      };
      mobile.installed[fighter.packageId!] = '0.2.0';
      mobile.changed();
      await tester.pumpAndSettle();
      expect(find.text('Uninstall'), findsNothing);
      await tester.ensureVisible(find.text('Install downloaded APK'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Install downloaded APK'));
      await tester.pumpAndSettle();
      expect(find.text('Keep your installed game'), findsOneWidget);
      expect(find.text('Uninstall'), findsNothing);
      expect(phone.uninstalledPackages, isEmpty);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      mobile.downloads.remove('shadow-strike-arena.dev');
      mobile.installed[fighter.packageId!] = '0.4.0';
      expect(mobile.versionSummary(fighter, true), contains('Up to date'));
      android['id'] = 42;
      expect(mobile.downloadApks(Release(metadata), project: fighter), isEmpty);
      await tester.runAsync(() => mobile.refreshProject(fighter, force: true));
      await tester.pumpAndSettle();
      expect(mobile.states[fighter.id]!.latest(true), isNull);
      expect(find.textContaining('0.4.1'), findsNothing);
      expect(find.text('Install'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('Deck opens the Riverfold tar-only preview from the games list', (
    tester,
  ) async {
    if (!LinuxStore.supported) return;
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final lib = (await tester.runAsync(
      () => library(
        releaseResponse: (url) =>
            url.path == '/repos/khonager/Riverfold/releases/tags/native-v0.1.0'
            ? Future.value(
                http.Response(
                  jsonEncode({
                    'tag_name': 'native-v0.1.0',
                    'target_commitish':
                        '60f9fe7fffa41eb9c3c3cbb62087fa42898ef254',
                    'prerelease': true,
                    'draft': false,
                    'html_url':
                        'https://github.com/khonager/Riverfold/releases/tag/native-v0.1.0',
                    'published_at': '2026-12-26T07:59:05Z',
                    'assets': [
                      {
                        'id': 945215625,
                        'name': 'RiverfoldCurrents-0.1.0-Windows-x86_64.zip',
                        'size': 38304013,
                        'digest':
                            'sha256:9447384badf5fd0e8bb75f4824c83ec622b295a83cc6f7eecdcdc30516c7c4c5',
                        'state': 'uploaded',
                        'url':
                            'https://api.github.com/repos/khonager/Riverfold/releases/assets/945215625',
                        'browser_download_url':
                            'https://github.com/khonager/Riverfold/releases/download/native-v0.1.0/RiverfoldCurrents-0.1.0-Windows-x86_64.zip',
                      },
                      {
                        'id': 945215624,
                        'name': 'RiverfoldCurrents-0.1.0-Linux-x86_64.tar.gz',
                        'size': 31151335,
                        'digest':
                            'sha256:15bde400598d344dd246cbebe4e783165f5a7d3f2d6e14e2c4e9cb971d6ca512',
                        'state': 'uploaded',
                      },
                    ],
                  }),
                  200,
                ),
              )
            : null,
      ),
    ))!;
    addTearDown(lib.dispose);
    lib.github.token = 'test-only';
    final games = lib.projects.where((p) => p.linuxX64 != null).toList();
    final river = games.singleWhere((p) => p.id == 'riverfold-currents');
    final original = lib.projects.singleWhere((p) => p.id == 'riverfold');
    expect(original.packageId, 'org.riverfold.game');
    expect(river.activityKey, isNot(original.activityKey));
    expect(lib.releaseSource(river), same(lib.github));
    final native = lib.states[river.id]!.latest(true)!;
    expect(original.includesRelease(native), isFalse);
    GameDelivery? windows(bool dev) =>
        GameDelivery.resolve(river, [native], TargetPlatform.windows, dev);
    expect(windows(false), isNull);
    expect(
      windows(true)?.url,
      'https://github.com/khonager/Riverfold/releases/download/native-v0.1.0/RiverfoldCurrents-0.1.0-Windows-x86_64.zip',
    );
    expect(
      river.includesRelease(
        Release({'tag_name': 'unstable-dev.12', 'prerelease': true}),
      ),
      isFalse,
    );
    expect(
      original.includesRun(BuildRun({'head_branch': river.distributionBranch})),
      isFalse,
    );
    expect(river.packageId, isNull);
    expect(river.linuxX64!['private'], isTrue);
    expect(river.linuxX64!['executable'], 'Riverfold-Linux/Riverfold.x86_64');
    expect(river.linuxX64!['files'], ['Riverfold-Linux/Riverfold.pck']);
    await tester.pumpWidget(
      MaterialApp(
        home: GameLibrary(
          library: lib,
          projects: games,
          store: _PreviousPreview(),
          offline: Directory('no-offline-build'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final entry = find.text(river.name);
    await tester.ensureVisible(entry);
    await tester.pumpAndSettle();
    await tester.tap(entry);
    await tester.pumpAndSettle();
    expect(find.text('Install'), findsNothing);
    expect(find.text('View development build'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.textContaining('Available 0.1.0'), findsOneWidget);
    expect(find.text('Install'), findsOneWidget);
    expect(lib.prefersDevelopment(river), isTrue);
    expect(lib.prefersDevelopment(original), isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('game details offer a verified Windows ZIP only on Windows', (
    tester,
  ) async {
    const owner = 'khonager/core';
    const name = 'OddShift-1.6.0-Windows-x86_64.zip';
    const address =
        'https://github.com/$owner/releases/download/odd-shift-1.6.0/$name';
    final device = TestDevice();
    final lib = (await tester.runAsync(
      () => library(
        device: device,
        releaseResponse: (url) =>
            url.path.endsWith('/releases/tags/odd-shift-1.6.0')
            ? Future.value(
                http.Response(
                  jsonEncode({
                    'target_commitish':
                        'fb3a1877498978498ea600b54656a53ee76f664d',
                    'tag_name': 'odd-shift-1.6.0',
                    'draft': false,
                    'prerelease': false,
                    'published_at': '2026-12-26T00:00:00Z',
                    'html_url':
                        'https://github.com/$owner/releases/tag/odd-shift-1.6.0',
                    'assets': [
                      {
                        'id': 945837824,
                        'state': 'uploaded',
                        'name': name,
                        'size': 44812818,
                        'digest':
                            'sha256:ecd2be25fa20302960cd228f2d4ffd4ca62ac7cbac69bdb848946f23561d1b6d',
                        'url':
                            'https://api.github.com/repos/$owner/releases/assets/945837824',
                        'browser_download_url': address,
                      },
                    ],
                  }),
                  200,
                ),
              )
            : null,
      ),
    ))!;
    addTearDown(lib.dispose);
    final project = lib.projects.firstWhere((p) => p.id == 'odd-shift');
    Future<void> show(TargetPlatform platform) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: platform),
          home: DetailsScreen(project: project, library: lib),
        ),
      );
      await tester.pumpAndSettle();
    }

    await show(TargetPlatform.windows);
    final download = find.text('Download for Windows x64');
    expect(download, findsOneWidget);
    await tester.tap(download);
    await tester.pumpAndSettle();
    expect(device.openedUrls, [address]);
    await show(TargetPlatform.android);
    expect(download, findsNothing);
    expect(find.textContaining('No verified build'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Core and TipStroke open their Windows preview ZIPs', (
    tester,
  ) async {
    final device = TestDevice();
    final lib = (await tester.runAsync(() => library(device: device)))!;
    addTearDown(lib.dispose);
    for (final name in ['Core', 'TipStroke']) {
      final project = lib.projects.singleWhere((p) => p.name == name);
      await tester.pumpWidget(
        MaterialApp(
          home: DetailsScreen(
            key: ValueKey(name),
            project: project,
            library: lib,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Download for Windows x64'));
      await tester.pumpAndSettle();
      expect(
        device.openedUrls.last,
        startsWith('${project.githubUrl}/releases/download/windows-v'),
      );
      expect(device.openedUrls.last, endsWith('/$name-Windows-x64.zip'));
    }
  });

  testWidgets('TipStroke compares the Android APK and excludes Pantheon', (
    tester,
  ) async {
    final lib = (await tester.runAsync(
      () => library(device: AndroidTestDevice()),
    ))!;
    addTearDown(lib.dispose);
    final p = lib.projects.singleWhere((p) => p.id == 'tipstroke');
    lib.installed[p.packageId!] = '0.1.2';
    lib.states[p.id]!.releases = parseReleases([
      release('linux-unstable-${'a' * 40}', true, '2026-12-14')
        ..['assets'] = [
          {'name': 'TipStroke.apk'},
          {'name': 'tipstroke.json'},
        ],
      release('dev', true, '2026-12-13')
        ..['body'] = 'Version: 0.1.3-dev.205'
        ..['assets'] = [
          {'name': 'TipStroke-dev.apk'},
        ],
      release('v0.1.2', false, '2026-12-10')
        ..['assets'] = [
          {'name': 'TipStroke-v0.1.2.apk'},
        ],
    ]);
    expect(lib.compatibleReleases(p, true).single.tag, 'dev');
    expect(lib.versionSummary(p, true), contains('Update available'));
    expect(lib.versionSummary(p, false), contains('Up to date'));
  });

  test('Windows previews leave Android channel selection intact', () {
    final parsed = parseReleases([
      release('windows-v0.1.2-preview.1', true, '2026-12-13')..['assets'] = [],
      release('dev', true, '2026-12-12'),
    ]);
    expect(parsed.single.tag, 'dev');
  });

  testWidgets('sorts apps by update, category, and name', (tester) async {
    final lib = (await tester.runAsync(() => library()))!;
    addTearDown(lib.dispose);
    lib.states['core']!.releases = [
      Release(release('v2', false, '2026-10-20T12:00:00Z')),
    ];
    await tester.pumpWidget(CoreApp(library: lib));
    await tester.pumpAndSettle();

    String firstApp() =>
        tester.widget<AppRow>(find.byType(AppRow).first).project.name;
    expect(firstApp(), 'Core');

    await tester.tap(find.byTooltip('Sort apps'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Name').last);
    await tester.pumpAndSettle();
    expect(firstApp(), 'AdWise');

    await tester.tap(find.byTooltip('Sort apps'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Category').last);
    await tester.pumpAndSettle();
    final rows = tester.widgetList<AppRow>(find.byType(AppRow)).toList();
    expect(rows.take(3).map((row) => row.project.name), [
      'AdWise',
      'Trace',
      'TipStroke',
    ]);
  });

  testWidgets('latest release includes its local publication time', (
    tester,
  ) async {
    final lib = (await tester.runAsync(() => library()))!;
    addTearDown(lib.dispose);
    final date = lib.states['core']!.latest(false)!.date.toLocal();
    await tester.pumpWidget(CoreApp(library: lib));
    await tester.pumpAndSettle();
    final time = TimeOfDay.fromDateTime(
      date,
    ).format(tester.element(find.byType(AppRow).first));
    await tester.tap(find.text('Core').last);
    await tester.pumpAndSettle();
    expect(find.text(time), findsOneWidget);
  });

  testWidgets('can select a previous release to install', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final device = AndroidTestDevice();
    final lib = (await tester.runAsync(() => library(device: device)))!;
    addTearDown(lib.dispose);
    Map<String, dynamic> asset(String name) => {
      'name': name,
      'browser_download_url':
          'https://github.com/owner/sample/releases/download/v1.1.0/$name',
    };
    final releases = lib.states['trans']!.releases;
    releases.firstWhere((release) => !release.dev).json['assets'] = [
      asset('app-universal.apk'),
    ];
    releases.insert(
      0,
      Release(
        release('v2.0.0', false, '2026-10-01')
          ..['assets'] = [asset('app-linux.tar.gz')],
      ),
    );
    releases.addAll([
      Release(
        release('v1.1.0', false, '2026-08-01')
          ..['assets'] = [
            asset('app-x86_64.apk'),
            asset('app-arm64-v8a.apk'),
            asset('app-linux.tar.gz'),
          ],
      ),
      Release(
        release('v1.0.0', false, '2026-07-01')
          ..['assets'] = [asset('app-linux.tar.gz')],
      ),
      Release(
        release('v0.9.0', false, '2026-06-01')
          ..['assets'] = [asset('app-x86_64.apk')],
      ),
    ]);
    await tester.pumpWidget(CoreApp(library: lib));
    await tester.pumpAndSettle();
    expect(find.textContaining('Latest v2.0.0'), findsNothing);
    await tester.tap(find.text('Trans'));
    await tester.pumpAndSettle();
    expect(find.text('Latest compatible release'), findsOneWidget);
    expect(find.text('Reinstall'), findsOneWidget);
    await tester.ensureVisible(find.text('Other versions'));
    await tester.tap(find.text('Other versions'));
    await tester.pumpAndSettle();
    expect(find.text('App versions'), findsOneWidget);
    expect(find.text('v2.0.0'), findsNothing);
    expect(find.text('v1.0.0'), findsNothing);
    expect(find.text('v0.9.0'), findsNothing);
    await tester.tap(find.text('v1.1.0').last);
    await tester.pumpAndSettle();
    expect(find.text('Previous release'), findsOneWidget);
    await tester.ensureVisible(find.text('Downgrade'));
    await tester.tap(find.text('Downgrade'));
    await tester.pumpAndSettle();
    expect(device.downloadedApks, [('v1.1.0', 'app-arm64-v8a.apk')]);
    expect(find.text('Other versions'), findsNothing);
    await tester.ensureVisible(find.text('Install downloaded APK'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Install downloaded APK'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Uninstalling clears'), findsOneWidget);
    expect(device.uninstalledPackages, isEmpty);
    await tester.tap(find.widgetWithText(FilledButton, 'Uninstall'));
    await tester.pumpAndSettle();
    expect(device.uninstalledPackages, [
      lib.projects.firstWhere((p) => p.id == 'trans').packageId,
    ]);
  });

  testWidgets('Other versions updates while a project refresh is in flight', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    Completer<http.Response>? response;
    final lib = (await tester.runAsync(
      () => library(
        releaseResponse: (url) => url.path == '/repos/khonager/Trans/releases'
            ? response?.future
            : null,
      ),
    ))!;
    addTearDown(lib.dispose);
    final previous = release('v1.1.0', false, '2026-08-01');
    lib.states['trans']!.releases.add(Release(previous));
    await tester.pumpWidget(CoreApp(library: lib));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Trans'));
    await tester.pumpAndSettle();

    final pending = response = Completer<http.Response>();
    await tester.tap(find.byTooltip('Refresh project'));
    await tester.pump();
    expect(lib.states['trans']!.loading, isTrue);
    await tester.ensureVisible(find.text('Other versions'));
    await tester.tap(find.text('Other versions'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('App versions'), findsOneWidget);
    expect(find.text('v1.3.0'), findsNothing);

    pending.complete(
      http.Response(
        jsonEncode([
          release('v1.3.0', false, '2026-10-01'),
          release('v1.2.0', false, '2026-09-01'),
          previous,
        ]),
        200,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('App versions'), findsOneWidget);
    expect(find.widgetWithText(ListTile, 'v1.3.0'), findsOneWidget);
    expect(
      tester.widget<ListTile>(find.widgetWithText(ListTile, 'v1.3.0')).selected,
      isTrue,
    );
  });

  testWidgets('remembers a version when APK compatibility is unclear', (
    tester,
  ) async {
    final lib = (await tester.runAsync(
      () => library(device: AndroidTestDevice()),
    ))!;
    addTearDown(lib.dispose);
    final state = lib.states['trans']!;
    state.releases.add(Release(release('v1.1.0', false, '2026-08-01')));
    await tester.pumpWidget(CoreApp(library: lib));
    await tester.pumpAndSettle();

    Future<void> openDetails() async {
      await tester.tap(find.text('Trans'));
      await tester.pumpAndSettle();
    }

    Future<void> closeDetails() async {
      await tester.pageBack();
      await tester.pumpAndSettle();
    }

    await openDetails();
    await tester.ensureVisible(find.text('Other versions'));
    await tester.tap(find.text('Other versions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('v1.1.0'));
    await tester.pumpAndSettle();
    await closeDetails();
    await openDetails();
    expect(find.text('v1.1.0'), findsOneWidget);

    await closeDetails();
    state.latest(false)!.json['assets'] = [
      {'name': 'app-arm64-v8a.apk'},
    ];
    await openDetails();
    expect(find.text('v1.2.0'), findsOneWidget);
  });

  testWidgets('keeps release details and uninstall when no APK matches', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final device = AndroidTestDevice();
    final lib = (await tester.runAsync(() => library(device: device)))!;
    addTearDown(lib.dispose);
    final release = lib.states['trans']!.latest(false)!;
    release.json['assets'] = [
      {'name': 'app-x86_64.apk'},
    ];
    await tester.pumpWidget(CoreApp(library: lib));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Trans'));
    await tester.pumpAndSettle();

    expect(find.text('No APK for this device is available.'), findsOneWidget);
    final githubLink = find.text('View release on GitHub');
    await tester.ensureVisible(githubLink);
    await tester.tap(githubLink);
    await tester.pumpAndSettle();
    expect(device.openedUrls, [release.url]);

    final uninstall = find.text('Uninstall');
    await tester.ensureVisible(uninstall);
    await tester.tap(uninstall);
    await tester.pumpAndSettle();
    expect(device.uninstalledPackages, [
      lib.projects.firstWhere((p) => p.id == 'trans').packageId,
    ]);

    final changelog = find.text('Changelog');
    await tester.scrollUntilVisible(
      changelog,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(changelog, findsOneWidget);
  });

  testWidgets('opening one app fetches only that repository', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final paths = <String>[];
    final lib = Library(
      preferences: await SharedPreferences.getInstance(),
      device: TestDevice(),
      github: GitHub(
        client: MockClient((request) async {
          paths.add(request.url.path);
          return request.url.path.endsWith('/actions/runs')
              ? http.Response(jsonEncode({'workflow_runs': []}), 200)
              : http.Response('[]', 200);
        }),
      ),
    );
    addTearDown(lib.dispose);
    await tester.runAsync(lib.init);
    expect(paths, isEmpty);
    await tester.pumpWidget(CoreApp(library: lib));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Core').last);
    await tester.pumpAndSettle();
    expect(paths, hasLength(3));
    expect(
      paths.every((path) => path.startsWith('/repos/khonager/core/')),
      isTrue,
    );
  });

  testWidgets('desktop details show commits without scrolling the app list', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final lib = (await tester.runAsync(() => library()))!;
    addTearDown(lib.dispose);
    await tester.pumpWidget(CoreApp(library: lib));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Core').last);
    await tester.pumpAndSettle();
    expect(find.text('Recent commits'), findsOneWidget);
    expect(find.text('Add a new feature'), findsOneWidget);
    expect(find.byTooltip('Build passed'), findsOneWidget);
    expect(find.text('View build steps'), findsOneWidget);
    await tester.tap(find.text('View build steps'));
    await tester.pumpAndSettle();
    expect(find.text('Compile'), findsOneWidget);
    expect((lib.device as TestDevice).openedUrls, isEmpty);
  });

  testWidgets('only the device build is visible until other workflows expand', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final lib = (await tester.runAsync(
      () => library(device: AndroidTestDevice()),
    ))!;
    addTearDown(lib.dispose);
    lib.states['core']!.recentRuns = [
      BuildRun(run(9, 3, 'success')..['name'] = 'Core Windows'),
      BuildRun(run(8, 2, 'success')..['name'] = 'Flutter Quality'),
      BuildRun(run(7, 1, 'failure')..['name'] = 'Core app'),
    ];
    await tester.pumpWidget(CoreApp(library: lib));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Core').last);
    await tester.pumpAndSettle();
    final toggle = find.text('Other workflows (2)');
    expect(find.text('Core app'), findsOneWidget);
    expect(find.text('Core Windows'), findsNothing);
    expect(find.text('Flutter Quality'), findsNothing);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(find.text('Core app'), findsOneWidget);
    expect(find.text('Core Windows'), findsOneWidget);
    expect(find.text('Flutter Quality'), findsOneWidget);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(find.text('Copy full log'), findsOneWidget);
  });

  testWidgets(
    'each project remembers its release channel across refresh and restart',
    (tester) async {
      Future<Library> launch({bool restart = false}) async {
        await tester.pumpWidget(const SizedBox.shrink());
        final lib = (await tester.runAsync(
          () => library(restart: restart, device: AndroidTestDevice()),
        ))!;
        addTearDown(lib.dispose);
        await tester.pumpWidget(CoreApp(library: lib));
        await tester.pumpAndSettle();
        return lib;
      }

      Future<void> tap(Finder finder) async {
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      Future<void> back() async {
        await tester.pageBack();
        await tester.pumpAndSettle();
      }

      void expectChannel(bool development) {
        final selector = tester.widget<SegmentedButton<bool>>(
          find.byType(SegmentedButton<bool>),
        );
        expect(selector.selected, {development});
        expect(
          find.text(development ? 'v1.3.0-dev.4' : 'v1.2.0'),
          findsOneWidget,
        );
      }

      final first = await launch();
      await tap(find.text('Trans'));
      expectChannel(false);
      await tap(find.text('Development'));
      await tap(find.byTooltip('Refresh project'));
      expectChannel(true);
      await back();
      await first.refresh();
      await tester.pumpAndSettle();
      await tap(find.text('Core').last);
      expectChannel(false);
      await back();
      await tap(find.text('Trans'));
      expectChannel(true);

      final second = await launch(restart: true);
      await tap(find.text('Trans'));
      expectChannel(true);
      final state = second.states['trans']!;
      state.releases.removeWhere((release) => release.dev);
      second.changed();
      await tester.pumpAndSettle();
      expect(
        find.text('No development release published yet.'),
        findsOneWidget,
      );
      await tap(find.byTooltip('Refresh project'));
      expectChannel(true);
      await tap(find.text('Stable'));
      expectChannel(false);

      await launch(restart: true);
      await tap(find.text('Trans'));
      expectChannel(false);
    },
  );

  testWidgets('invalid saved channel opens Stable', (tester) async {
    final lib = (await tester.runAsync(() => library()))!;
    addTearDown(lib.dispose);
    await lib.preferences.setString('release.development.trans', 'invalid');
    await tester.pumpWidget(CoreApp(library: lib));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Trans'));
    await tester.pumpAndSettle();
    expect(find.text('v1.2.0'), findsOneWidget);
  });

  testWidgets('development tab shows commits from its release tag', (
    tester,
  ) async {
    final lib = (await tester.runAsync(() => library()))!;
    addTearDown(lib.dispose);
    await tester.pumpWidget(CoreApp(library: lib));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Core').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Development'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Add development feature'),
      400,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Recent development commits'), findsOneWidget);
    expect(find.text('Add development feature'), findsOneWidget);
    expect(find.text('Add a new feature'), findsNothing);
  });

  testWidgets('active build shows current step and prior-build estimates', (
    tester,
  ) async {
    final lib = (await tester.runAsync(() => library()))!;
    addTearDown(lib.dispose);
    final started = DateTime.now().toUtc().subtract(const Duration(minutes: 3));
    final state = lib.states['core']!;
    state.recentRuns = [
      BuildRun({
        ...run(8, 1, '', status: 'in_progress'),
        'run_started_at': started.toIso8601String(),
      }),
    ];
    state.buildDetails[8] = BuildDetails(
      jobs: [
        BuildJob({
          'name': 'Android',
          'steps': [
            {
              'number': 1,
              'name': 'Compile',
              'status': 'in_progress',
              'started_at': started.toIso8601String(),
            },
          ],
        }),
      ],
      previousJobs: [
        BuildJob({
          'name': 'Android',
          'started_at': '2026-10-19T10:00:00Z',
          'completed_at': '2026-10-19T10:10:00Z',
          'steps': [
            {
              'number': 1,
              'name': 'Compile',
              'status': 'completed',
              'conclusion': 'success',
              'started_at': '2026-10-19T10:00:00Z',
              'completed_at': '2026-10-19T10:10:00Z',
            },
          ],
        }),
      ],
    );
    await tester.pumpWidget(CoreApp(library: lib));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Core').last);
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).last, const Offset(0, -700));
    await tester.pumpAndSettle();
    expect(find.text('Now: Android · Compile'), findsOneWidget);
    expect(find.text('Estimated progress · 30%'), findsOneWidget);
    expect(find.text('0 of 1 steps completed'), findsOneWidget);
    final bar = tester.widget<LinearProgressIndicator>(
      find
          .descendant(
            of: find.byType(DetailsScreen),
            matching: find.byType(LinearProgressIndicator),
          )
          .first,
    );
    expect(bar.value, closeTo(0.30, 0.01));
    expect(find.textContaining('Current step: ~10 min total'), findsOneWidget);
    expect(find.textContaining('Build: ~10 min total'), findsOneWidget);
  });

  testWidgets('recent commits appear in app details and open on GitHub', (
    tester,
  ) async {
    final now = DateTime.now();
    final recent = now.subtract(const Duration(hours: 23));
    final older = now.subtract(const Duration(hours: 25));
    final commits = [
      {
        'sha': 'abcdef123456789',
        'html_url': 'https://github.com/khonager/core/commit/abcdef123456789',
        'commit': {
          'message': 'Add a new feature\nMore details',
          'committer': {'date': recent.toUtc().toIso8601String()},
        },
      },
      {
        'sha': 'fedcba987654321',
        'html_url': 'https://github.com/khonager/core/commit/fedcba987654321',
        'commit': {
          'message': 'Older commit',
          'committer': {'date': older.toUtc().toIso8601String()},
        },
      },
    ];
    final lib = (await tester.runAsync(() => library(stableCommits: commits)))!;
    addTearDown(lib.dispose);
    await tester.pumpWidget(CoreApp(library: lib));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Core').last);
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).last, const Offset(0, -3000));
    await tester.pumpAndSettle();
    expect(find.text('Recent commits'), findsOneWidget);
    final recentCommit = find.text('Add a new feature');
    expect(recentCommit, findsOneWidget);
    final context = tester.element(recentCommit);
    final localizations = MaterialLocalizations.of(context);
    final recentTime = TimeOfDay.fromDateTime(recent).format(context);
    expect(
      find.text(
        '${localizations.formatMediumDate(recent)} · $recentTime · abcdef1',
      ),
      findsOneWidget,
    );
    expect(
      find.text('${localizations.formatMediumDate(older)} · fedcba9'),
      findsOneWidget,
    );
    await tester.tap(recentCommit);
    await tester.pumpAndSettle();
    expect((lib.device as TestDevice).openedUrls, [
      'https://github.com/khonager/core/commit/abcdef123456789',
    ]);
  });

  testWidgets('installed app icon opens the app while row opens details', (
    tester,
  ) async {
    final lib = (await tester.runAsync(() => library()))!;
    addTearDown(lib.dispose);
    lib.installed['de.khonager.trans'] = '1.0';
    lib.changed();
    await tester.pumpWidget(CoreApp(library: lib));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Open Trans'));
    await tester.pumpAndSettle();
    expect((lib.device as TestDevice).launchedPackages, ['de.khonager.trans']);
    expect(find.text('v1.2.0'), findsNothing);
    lib.installed.remove('de.khonager.trans');
    lib.installed['de.khonager.trans.unstable'] = '1.1-dev';
    lib.changed();
    await tester.pump();
    await tester.tap(find.byTooltip('Open Trans'));
    await tester.pumpAndSettle();
    expect((lib.device as TestDevice).launchedPackages, [
      'de.khonager.trans',
      'de.khonager.trans.unstable',
    ]);
    await tester.tap(find.text('Trans'));
    await tester.pumpAndSettle();
    expect(find.text('v1.2.0'), findsOneWidget);
    await tester.tap(find.byTooltip('Open Trans'));
    await tester.pumpAndSettle();
    expect(
      (lib.device as TestDevice).launchedPackages.last,
      'de.khonager.trans.unstable',
    );
    lib.installed['de.khonager.trans'] = '1.0';
    lib.changed();
    await tester.pump();
    await tester.tap(find.byTooltip('Open Trans'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Development'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Open Trans'));
    await tester.pumpAndSettle();
    expect((lib.device as TestDevice).launchedPackages.skip(2), [
      'de.khonager.trans.unstable',
      'de.khonager.trans',
      'de.khonager.trans.unstable',
    ]);
  });

  testWidgets('search, details, release channels and notification sheet work', (
    tester,
  ) async {
    final lib = (await tester.runAsync(() => library()))!;
    addTearDown(lib.dispose);
    await tester.pumpWidget(CoreApp(library: lib));
    await tester.pumpAndSettle();
    expect(find.text('Trans'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'trans');
    await tester.pump();
    expect(find.text('TypeSync'), findsNothing);
    await tester.tap(find.text('Trans'));
    await tester.pumpAndSettle();
    expect(find.text('v1.2.0'), findsOneWidget);
    await tester.tap(find.text('Development'));
    await tester.pumpAndSettle();
    expect(find.text('v1.3.0-dev.4'), findsOneWidget);
    await tester.tap(find.byTooltip('Notification preferences'));
    await tester.pumpAndSettle();
    expect(find.text('Failed builds'), findsOneWidget);
    expect(find.text('Ratings'), findsNothing);
  });
  testWidgets('signing mismatch explains recovery and opens the release', (
    tester,
  ) async {
    final lib = (await tester.runAsync(() => library()))!;
    addTearDown(lib.dispose);
    lib.downloads['core.dev'] = {'phase': 'ready'};
    await tester.pumpWidget(CoreApp(library: lib));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Core').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Development'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Install downloaded APK'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Install downloaded APK'));
    await tester.pumpAndSettle();
    expect(find.text('Cannot update this app'), findsOneWidget);
    expect(find.textContaining('different signing key'), findsOneWidget);
    await tester.tap(find.text('Open release'));
    await tester.pumpAndSettle();
    expect((lib.device as TestDevice).openedUrls, [
      'https://github.com/owner/sample/releases/tag/v1.3.0-dev.4',
    ]);
  });
  testWidgets('catalog remains usable offline and explains missing data', (
    tester,
  ) async {
    final lib = (await tester.runAsync(() => library(offline: true)))!;
    addTearDown(lib.dispose);
    await tester.pumpWidget(CoreApp(library: lib));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Trans'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Check your connection'), findsWidgets);
    expect(find.text('No stable release published yet.'), findsNothing);
  });
  for (final size in [const Size(390, 844), const Size(1280, 900)]) {
    testWidgets('layout ${size.width}', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final lib = (await tester.runAsync(() => library()))!;
      addTearDown(lib.dispose);
      await tester.pumpWidget(CoreApp(library: lib));
      if (size.width < 900) {
        final context = tester.element(find.byType(MaterialApp));
        for (final icon
            in lib.projects.map((p) => p.icon).whereType<String>()) {
          await tester.runAsync(() => precacheImage(AssetImage(icon), context));
        }
      }
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      if (size.width < 900) {
        // The reference raster is generated on Linux.
        if (Platform.isLinux) {
          await expectLater(
            find.byType(MaterialApp),
            matchesGoldenFile('goldens/library-390.png'),
          );
        } else {
          expect(find.text('Trans'), findsOneWidget);
        }
      } else {
        expect(tester.getSize(find.byType(RefreshIndicator).first).width, 390);
        expect(
          find.text('Choose an app to explore its releases.'),
          findsOneWidget,
        );
      }
      await tester.tap(find.text('Trans'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      if (size.width < 900) {
        // The reference raster is generated on Linux.
        if (Platform.isLinux) {
          await expectLater(
            find.byType(MaterialApp),
            matchesGoldenFile('goldens/details-390.png'),
          );
        } else {
          expect(find.text('Trans'), findsOneWidget);
        }
      } else {
        expect(tester.getSize(find.byType(RefreshIndicator).first).width, 390);
        expect(find.text('Latest stable release'), findsOneWidget);
        expect(find.text('v1.2.0'), findsOneWidget);
      }
    });
  }
  testWidgets('phone supports 200 percent text scaling', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final lib = (await tester.runAsync(() => library()))!;
    addTearDown(lib.dispose);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(CoreApp(library: lib));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'trans');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Trans'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
