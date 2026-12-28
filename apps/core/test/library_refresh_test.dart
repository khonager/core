import 'dart:async';
import 'dart:convert';

import 'package:core_app/data/github.dart';
import 'package:core_app/data/github_auth.dart';
import 'package:core_app/data/library.dart';
import 'package:core_app/domain/project.dart';
import 'package:core_app/platform/device.dart';
import 'package:core_app/ui/details_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

class TestDevice extends Device {
  @override
  bool get android => false;
}

class UpdateDevice extends TestDevice {
  String job = 'auto-job';
  @override
  Future<void> installAutomatic(String id, String approved) async {
    expect(approved, job);
    installsStarted.add(id);
  }

  final downloadsStarted = <(String, String?)>[];
  final installsStarted = <String>[];
  @override
  bool get android => true;
  @override
  Future<String?> readGitHubAuth() async => null;
  @override
  Future<String?> readToken() async => null;
  @override
  Future<Map<String, dynamic>> status(String id, String? packageId) async => {
    'phase': downloadsStarted.any((download) => download.$1 == id)
        ? 'ready'
        : 'none',
    if (downloadsStarted.any((d) => d.$1 == id)) 'transferId': job,
    if (packageId != null) 'version': '1.0.0',
  };
  @override
  Future<String?> download(
    String id,
    String name,
    String url,
    String? packageId, {
    String? releaseTag,
    Map<String, dynamic>? asset,
  }) async {
    downloadsStarted.add((id, releaseTag));
    return job;
  }

  @override
  Future<void> install(String id) async {
    installsStarted.add(id);
  }
}

class TraceDevice extends UpdateDevice {
  String phase = 'none';
  String version = '0.1.0-dev.47';
  List<String> abis = ['arm64-v8a'];
  @override
  Future<List<String>> supportedAbis() async => abis;
  @override
  Future<int?> androidApi() async => 34;
  @override
  Future<Map<String, dynamic>> status(String id, String? packageId) async => {
    'phase': id == 'trace.dev' && downloadsStarted.isNotEmpty ? phase : 'none',
    if (id == 'trace.dev' && downloadsStarted.isNotEmpty) ...{
      'transferId': job,
      'releaseTag': 'dev-latest',
      'targetDigest':
          'sha256:fa1af7333d617a1c42f617d50d4749e118900f1cef295a77b2c65bb96535cbb7',
    },
    if (packageId == 'chat.trace.client') 'version': version,
  };
  @override
  Future<String?> download(
    String id,
    String name,
    String url,
    String? packageId, {
    String? releaseTag,
    Map<String, dynamic>? asset,
  }) async {
    expect(packageId, 'chat.trace.client');
    expect(name, 'Trace-unstable-android.apk');
    expect(url, contains('core_asset=949241927'));
    phase = 'downloading';
    downloadsStarted.add((id, releaseTag));
    return job;
  }
}

class InterruptedDevice extends UpdateDevice {
  final renewed = Completer<(String, String, String)>();

  @override
  Future<Map<String, dynamic>> status(String id, String? packageId) async =>
      id == 'sample.stable'
      ? {
          'phase': 'downloading',
          'progress': 0.6,
          'job': 'original-job',
          'api':
              'https://api.github.com/repos/owner/sample/releases/assets/123',
        }
      : {'phase': 'none'};

  @override
  Future<void> renewDownload(String id, String job, String url) async {
    renewed.complete((id, job, url));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('an expired APK link renews the same partial download', () async {
    SharedPreferences.setMockInitialValues({});
    final device = InterruptedDevice();
    const signed = 'https://release-assets.githubusercontent.com/new';
    final github = GitHub(
      client: MockClient((request) async {
        expect(request.url.path, '/repos/owner/sample/releases/assets/123');
        return http.Response('', 302, headers: {'location': signed});
      }),
    )..token = 'test-token';
    final library =
        Library(
            preferences: await SharedPreferences.getInstance(),
            github: github,
            device: device,
          )
          ..projects = [
            const Project(
              id: 'sample',
              name: 'Sample',
              description: '',
              repository: 'owner/sample',
            ),
          ];
    addTearDown(library.dispose);
    await library.pollDevice();
    expect(await device.renewed.future, (
      'sample.stable',
      'original-job',
      signed,
    ));
    expect(device.downloadsStarted, isEmpty);
    expect(library.downloads['sample.stable']?['progress'], 0.6);
  });
  test(
    'a new launch uses cached metadata during the refresh interval',
    () async {
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      var requests = 0;
      GitHub github() => GitHub(
        client: MockClient((request) async {
          requests++;
          return request.url.path.endsWith('/actions/runs')
              ? http.Response(jsonEncode({'workflow_runs': []}), 200)
              : http.Response('[]', 200);
        }),
      );

      final first = Library(
        preferences: preferences,
        github: github(),
        device: TestDevice(),
      );
      await first.init();
      expect(requests, 0);
      await first.refreshProject(first.projects.first, automatic: true);
      expect(requests, greaterThan(0));
      first.dispose();

      requests = 0;
      final second = Library(
        preferences: preferences,
        github: github(),
        device: TestDevice(),
      );
      addTearDown(second.dispose);
      await second.init();
      expect(requests, 0);
      await second.refreshProject(second.projects.first, automatic: true);
      expect(requests, 0);
    },
  );

  test('rate limit stops requests for the rest of the catalog', () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    var requests = 0;
    final library = Library(
      preferences: preferences,
      github: GitHub(
        client: MockClient((_) async {
          requests++;
          return http.Response(
            '',
            403,
            headers: {'x-ratelimit-remaining': '0', 'retry-after': '120'},
          );
        }),
      ),
      device: TestDevice(),
    );
    addTearDown(library.dispose);
    await library.init();
    await library.refresh();
    expect(requests, 1);
    for (final project in library.projects) {
      expect(library.states[project.id]!.buildError, contains('rate limit'));
    }
    final reopened = Library(
      preferences: preferences,
      github: GitHub(
        client: MockClient((_) async {
          requests++;
          return http.Response('[]', 200);
        }),
      ),
      device: TestDevice(),
    );
    addTearDown(reopened.dispose);
    await reopened.init();
    expect(requests, 1);
  });

  test('explicit project refresh sees a push during the cooldown', () async {
    SharedPreferences.setMockInitialValues({});
    final requests = <http.Request>[];
    var pushed = false;
    final library = Library(
      preferences: await SharedPreferences.getInstance(),
      device: TestDevice(),
      github: GitHub(
        client: MockClient((request) async {
          requests.add(request);
          final body = switch (request.url.path.split('/').last) {
            'runs' => {'workflow_runs': []},
            'commits' => [
              {
                'sha': pushed ? 'bbbbbbbbbb' : 'aaaaaaaaaa',
                'commit': {
                  'message': pushed ? 'New push' : 'Previous commit',
                  'committer': {'date': '2026-11-19T12:00:00Z'},
                },
              },
            ],
            _ => [],
          };
          return http.Response(jsonEncode(body), 200, headers: {'etag': 'old'});
        }),
      ),
    );
    addTearDown(library.dispose);
    await library.init();
    final project = library.projects.first;
    await library.refreshProject(project, automatic: true);
    await library.refreshCommits(project);
    expect(library.commits.single.title, 'Previous commit');

    pushed = true;
    requests.clear();
    await library.refreshProject(project, force: true);
    await library.refreshCommits(project, automatic: false);

    expect(requests.map((r) => r.url.path.split('/').last), [
      'releases',
      'runs',
      'commits',
    ]);
    expect(
      requests.map((r) => r.headers['If-None-Match']),
      everyElement('old'),
    );
    expect(library.commits.single.title, 'New push');
  });

  test('sign-in clears the cooldown and refreshes with user access', () async {
    SharedPreferences.setMockInitialValues({});
    var authenticatedRequests = 0;
    final library = Library(
      preferences: await SharedPreferences.getInstance(),
      github: GitHub(
        client: MockClient((request) async {
          if (request.url.path == '/user') {
            expect(request.headers['Authorization'], 'Bearer ghu_test');
            return http.Response('{}', 200);
          }
          if (request.headers['Authorization'] == null) {
            return http.Response(
              '',
              403,
              headers: {'x-ratelimit-remaining': '0', 'retry-after': '120'},
            );
          }
          authenticatedRequests++;
          return request.url.path.endsWith('/actions/runs')
              ? http.Response(jsonEncode({'workflow_runs': []}), 200)
              : http.Response('[]', 200);
        }),
      ),
      device: TestDevice(),
    );
    addTearDown(library.dispose);
    await library.init();
    await library.refreshProject(library.projects.first, automatic: true);
    expect(library.github.rateLimited, isTrue);
    await library.connectCredentials(
      const GitHubCredentials(token: 'ghu_test'),
    );
    expect(library.github.rateLimited, isFalse);
    expect(authenticatedRequests, greaterThan(0));
    expect(library.states[library.projects.first.id]!.buildError, isNull);
  });

  test(
    'full library refresh stops when the anonymous budget runs low',
    () async {
      SharedPreferences.setMockInitialValues({});
      var requests = 0;
      final reset = DateTime.now().add(const Duration(hours: 1));
      final preferences = await SharedPreferences.getInstance();
      final library = Library(
        preferences: preferences,
        github: GitHub(
          client: MockClient((request) async {
            requests++;
            final remaining = 21 - requests;
            final headers = {
              'x-ratelimit-remaining': '$remaining',
              'x-ratelimit-reset': '${reset.millisecondsSinceEpoch ~/ 1000}',
            };
            return request.url.path.endsWith('/actions/runs')
                ? http.Response(
                    jsonEncode({'workflow_runs': []}),
                    200,
                    headers: headers,
                  )
                : http.Response('[]', 200, headers: headers);
          }),
        ),
        device: TestDevice(),
      );
      addTearDown(library.dispose);
      await library.init();
      expect(requests, 0);
      await library.refresh();
      expect(requests, 2);
      expect(library.refreshNotice, contains('running low'));
      final reopened = Library(
        preferences: preferences,
        github: GitHub(
          client: MockClient((_) async {
            requests++;
            throw StateError('The saved budget should stop a full refresh.');
          }),
        ),
        device: TestDevice(),
      );
      addTearDown(reopened.dispose);
      await reopened.init();
      await reopened.refresh();
      expect(requests, 2);
    },
  );

  test('build refresh reuses recent jobs and previous-run history', () async {
    SharedPreferences.setMockInitialValues({});
    var currentJobs = 0, previousJobs = 0, history = 0;
    final library = Library(
      preferences: await SharedPreferences.getInstance(),
      github: GitHub(
        client: MockClient((request) async {
          final path = request.url.path;
          if (path.endsWith('/actions/runs/8/jobs')) {
            currentJobs++;
            return http.Response(jsonEncode({'jobs': []}), 200);
          }
          if (path.endsWith('/actions/runs/7/jobs')) {
            previousJobs++;
            return http.Response(jsonEncode({'jobs': []}), 200);
          }
          if (path.contains('/actions/workflows/')) {
            history++;
            return http.Response(
              jsonEncode({
                'workflow_runs': [
                  {
                    'id': 7,
                    'workflow_id': 1,
                    'status': 'completed',
                    'conclusion': 'success',
                  },
                ],
              }),
              200,
            );
          }
          throw StateError('Unexpected request: $path');
        }),
      ),
      device: TestDevice(),
    );
    addTearDown(library.dispose);
    await library.init();
    final project = library.projects.first;
    final run = BuildRun({
      'id': 8,
      'workflow_id': 1,
      'status': 'in_progress',
      'head_branch': 'main',
    });
    await library.loadBuildDetails(project, run);
    await library.loadBuildDetails(project, run, force: true);
    expect(currentJobs, 1);
    expect(previousJobs, 1);
    expect(history, 1);
  });

  test('only the personal file portal survives startup and refresh', () async {
    const retired = ['wisec', 'safezone'];
    SharedPreferences.setMockInitialValues({
      for (final id in retired) 'autoUpdate.$id.dev': true,
      for (final id in retired) 'cache.v1.$id': '{"releases":[]}',
      'commits.cache.v2': jsonEncode({
        'entries': [
          for (final id in [...retired, 'files'])
            {
              'projectId': id,
              'commit': {'sha': id},
            },
        ],
      }),
    });
    final requests = <Uri>[];
    final library = Library(
      preferences: await SharedPreferences.getInstance(),
      github: GitHub(
        client: MockClient((request) async {
          requests.add(request.url);
          return request.url.path.endsWith('/actions/runs')
              ? http.Response(jsonEncode({'workflow_runs': []}), 200)
              : http.Response('[]', 200);
        }),
      ),
      device: TestDevice(),
    );
    addTearDown(library.dispose);
    void checkCatalog() {
      expect(library.error, isNull);
      final portals = library.projects.where(
        (p) => p.repository == 'khonager/files',
      );
      expect(portals.single.id, 'files');
      expect(portals.single.website, 'https://files.khonager.de');
      expect(library.commits.map((c) => c.project.id), ['files']);
      for (final id in retired) {
        expect(library.states, isNot(contains(id)));
      }
    }

    await library.init();
    checkCatalog();
    expect(requests, isEmpty);
    await library.refresh();
    checkCatalog();
  });

  test('recent commits load per repository and are cached', () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final requestedRepos = <String>[];
    GitHub github() => GitHub(
      client: MockClient((request) async {
        if (request.url.path.endsWith('/commits')) {
          final repo = request.url.path.split('/')[3];
          requestedRepos.add(request.url.path);
          return http.Response(
            jsonEncode([
              {
                'sha': '${repo}123456789',
                'html_url': 'https://github.com/owner/$repo/commit/1',
                'commit': {
                  'message': 'Add $repo feature\nMore detail',
                  'committer': {
                    'date': repo == 'core'
                        ? '2026-10-20T12:00:00Z'
                        : '2026-10-19T12:00:00Z',
                  },
                },
              },
            ]),
            200,
          );
        }
        return request.url.path.endsWith('/actions/runs')
            ? http.Response(jsonEncode({'workflow_runs': []}), 200)
            : http.Response('[]', 200);
      }),
    );

    final first = Library(
      preferences: preferences,
      github: github(),
      device: TestDevice(),
    );
    await first.init();
    await first.refreshCommits(first.projects.first);
    await first.refreshCommits(
      first.projects.firstWhere((p) => p.id == 'files'),
    );
    await first.refreshCommits(
      const Project(
        id: 'second-portal',
        name: 'Test portal',
        description: 'Another view of the same repository',
        repository: 'khonager/files',
      ),
    );
    expect(first.commits.first.project.id, 'core');
    expect(first.commits.first.title, 'Add core feature');
    expect(
      requestedRepos.where((path) => path.endsWith('/files/commits')),
      hasLength(1),
    );
    expect(requestedRepos.length, 2);
    first.dispose();

    requestedRepos.clear();
    final second = Library(
      preferences: preferences,
      github: github(),
      device: TestDevice(),
    );
    addTearDown(second.dispose);
    await second.init();
    await second.refreshCommits(second.projects.first);
    expect(second.commits.first.title, 'Add core feature');
    expect(requestedRepos, isEmpty);
  });

  test('stable and development commits keep separate caches', () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final requestedRefs = <String?>[];
    GitHub github() => GitHub(
      client: MockClient((request) async {
        if (request.url.path.endsWith('/commits')) {
          final ref = request.url.queryParameters['sha'];
          requestedRefs.add(ref);
          return http.Response(
            jsonEncode([
              {
                'sha': ref == null ? 'stable123456789' : 'dev123456789',
                'html_url': 'https://github.com/owner/core/commit/1',
                'commit': {
                  'message': ref == null ? 'Stable change' : 'Dev change',
                  'committer': {'date': '2026-10-22T12:00:00Z'},
                },
              },
            ]),
            200,
          );
        }
        return http.Response('[]', 200);
      }),
    );
    final first = Library(
      preferences: preferences,
      github: github(),
      device: TestDevice(),
    );
    await first.init();
    final project = first.projects.first;
    first.states[project.id]!.releases = [
      Release({
        'tag_name': 'dev',
        'prerelease': true,
        'published_at': '2026-10-22T12:00:00Z',
        'assets': [],
      }),
    ];
    await first.refreshCommits(project);
    await first.refreshCommits(project, dev: true);
    expect(requestedRefs, [null, 'dev']);
    expect(
      first.commits.where((entry) => entry.dev).single.title,
      'Dev change',
    );
    expect(
      first.commits.where((entry) => !entry.dev).single.title,
      'Stable change',
    );
    first.dispose();

    final second = Library(
      preferences: preferences,
      github: github(),
      device: TestDevice(),
    );
    addTearDown(second.dispose);
    await second.init();
    expect(
      second.commits.where((entry) => entry.dev).single.title,
      'Dev change',
    );
    expect(
      second.commits.where((entry) => !entry.dev).single.title,
      'Stable change',
    );
  });

  test(
    'loading more commits appends the next page and stops at the end',
    () async {
      SharedPreferences.setMockInitialValues({});
      final pages = <String?>[];
      final lib = Library(
        preferences: await SharedPreferences.getInstance(),
        device: TestDevice(),
        github: GitHub(
          client: MockClient((request) async {
            if (!request.url.path.endsWith('/commits')) {
              return http.Response('[]', 200);
            }
            final page = request.url.queryParameters['page'];
            pages.add(page);
            final count = page == '1' ? 5 : 2;
            return http.Response(
              jsonEncode([
                for (var i = 0; i < count; i++)
                  {
                    'sha': '$page${i}abcde123456789',
                    'html_url': 'https://github.com/owner/core/commit/$page-$i',
                    'commit': {
                      'message': 'Commit $page-$i',
                      'committer': {'date': '2026-10-22T12:00:00Z'},
                    },
                  },
              ]),
              200,
            );
          }),
        ),
      );
      addTearDown(lib.dispose);
      await lib.init();
      final project = lib.projects.first;
      await lib.refreshCommits(project);
      await lib.refreshCommits(project, loadMore: true);
      await lib.refreshCommits(project, loadMore: true);
      expect(pages, ['1', '2']);
      expect(
        lib.commits.where((commit) => commit.project.id == project.id),
        hasLength(7),
      );
      expect(lib.commitsHasMore[lib.commitKey(project, false)], false);
    },
  );

  testWidgets(
    'Trace opted-in startup and refresh share one verified Development update',
    (tester) async {
      const url = 'https://github.com/khonager/Trace/releases';
      final assets = [
        {
          'id': 949241927,
          'digest':
              'sha256:fa1af7333d617a1c42f617d50d4749e118900f1cef295a77b2c65bb96535cbb7',
          'name': 'Trace-unstable-android.apk',
          'size': 116916728,
          'browser_download_url':
              '$url/download/dev-latest/Trace-unstable-android.apk',
        },
      ];
      final row = {
        'tag_name': 'dev-latest',
        'prerelease': true,
        'draft': false,
        'published_at': '2026-12-26T23:42:00Z',
        'html_url': '$url/tag/dev-latest',
        'body': 'Version: `0.1.0-dev.55`',
        'assets': assets,
      };
      SharedPreferences.setMockInitialValues({
        'autoUpdate.trace.dev': true,
        'release.development.trace': true,
        'cache.v1.trace': jsonEncode({
          'releases': [row],
          'checked': '2026-12-26T23:42:00Z',
        }),
        'refresh.attempt.v1.trace': DateTime.now().millisecondsSinceEpoch,
      });
      final device = TraceDevice();
      final lib = Library(
        preferences: await SharedPreferences.getInstance(),
        device: device,
        github: GitHub(
          client: MockClient(
            (request) async => request.url.path.endsWith('/releases/latest')
                ? http.Response('{}', 404)
                : http.Response(
                    jsonEncode(
                      request.url.path.endsWith('/releases')
                          ? [row]
                          : {'workflow_runs': []},
                    ),
                    200,
                  ),
          ),
        ),
      );
      addTearDown(lib.dispose);
      await tester.runAsync(() async {
        await lib.init();
        await Future<void>.delayed(Duration.zero);
      });
      await tester.pumpAndSettle();
      final p = lib.projects.singleWhere((p) => p.id == 'trace');
      expect(lib.prefersDevelopment(p), isTrue);
      expect(device.downloadsStarted, [('trace.dev', 'dev-latest')]);
      await lib.refreshProject(p, force: true);
      expect(device.downloadsStarted, hasLength(1));
      expect(device.installsStarted, isEmpty);
      device.phase = 'ready';
      await lib.pollDevice();
      await lib.pollDevice();
      expect(device.installsStarted, ['trace.dev']);
      await tester.pumpWidget(
        MaterialApp(
          home: DetailsScreen(project: p, library: lib),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Latest 0.1.0-dev.55'), findsOneWidget);
      expect(find.textContaining('No matching release'), findsNothing);
      expect(find.text('Device compatibility unknown'), findsNothing);
      expect(find.text('Latest development release'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      device.phase = 'none';
      device.version = '0.1.0-dev.56';
      await lib.pollDevice();
      await lib.refreshProject(p, force: true);
      expect(device.downloadsStarted, hasLength(1));
      device.version = '0.1.0-dev.47';
      await lib.pollDevice();
      assets.single['name'] = 'unverified.apk';
      await lib.refreshProject(p, force: true);
      expect(lib.states[p.id]!.releaseError, isNull);
      expect(lib.compatibleReleases(p, true), isEmpty);
      expect(
        lib.downloadApks(lib.states[p.id]!.releases.first, project: p),
        hasLength(1),
      );
      assets.single['name'] = 'Trace-unstable-android.apk';
      device.abis[0] = 'x86';
      await lib.refreshProject(p, force: true);
      expect(lib.compatibleReleases(p, true), isEmpty);
      expect(device.downloadsStarted, hasLength(1));
      expect(device.installsStarted, hasLength(1));
    },
  );

  test('selected app updates download and ask Android to install', () async {
    SharedPreferences.setMockInitialValues({});
    final device = UpdateDevice();
    final lib = Library(
      preferences: await SharedPreferences.getInstance(),
      device: device,
      github: GitHub(
        client: MockClient((request) async {
          if (request.url.path.endsWith('/releases')) {
            return http.Response(
              jsonEncode([
                for (final (version, date, asset) in [
                  ('4.0.0', '2026-11-15', 'app-linux.tar.gz'),
                  ('3.0.0', '2026-11-10', 'app.apk'),
                  ('2.0.0', '2026-11-01', 'app-universal.apk'),
                  ('1.0.0', '2026-10-01', 'app-universal.apk'),
                ])
                  {
                    'tag_name': 'v$version',
                    'prerelease': false,
                    'draft': false,
                    'published_at': '${date}T12:00:00Z',
                    'html_url':
                        'https://github.com/khonager/core/releases/tag/v$version',
                    'assets': [
                      {
                        'name': asset,
                        'size': 100,
                        'browser_download_url':
                            'https://github.com/khonager/core/releases/download/v$version/$asset',
                      },
                    ],
                  },
              ]),
              200,
            );
          }
          return http.Response(jsonEncode({'workflow_runs': []}), 200);
        }),
      ),
    );
    addTearDown(lib.dispose);
    await lib.init();
    final project = lib.projects.first;
    await lib.setAutoUpdate(project, false, true);
    expect(lib.autoUpdateEnabled(project, false), isTrue);
    expect(device.downloadsStarted, [('${project.id}.stable', 'v2.0.0')]);
    expect(device.installsStarted, ['${project.id}.stable']);
    await lib.setAutoUpdate(project, false, false);
    expect(lib.autoUpdateEnabled(project, false), isFalse);
  });
}
