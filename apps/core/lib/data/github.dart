import 'dart:convert';

import 'package:http/http.dart' as http;

import '../domain/project.dart';

class GitHubException implements Exception {
  GitHubException(this.message, {this.needsAccess = false, this.statusCode});
  final bool needsAccess;
  final int? statusCode;
  final String message;
  @override
  String toString() => message;
}

// Never retry general errors or send a token to a download URL.
Future<T> checkCoreMetadata<T>(
  GitHub public,
  Future<GitHub?> Function()? quota,
  Future<T> Function(GitHub) check,
) async {
  try {
    return await check(public);
  } on GitHubException catch (e) {
    if (quota == null || (e.statusCode != 429 && !public.rateLimited)) rethrow;
    final signed = await quota();
    if (signed == null) rethrow;
    return check(signed);
  }
}

class GitHub {
  GitHub({http.Client? client}) : client = client ?? http.Client();
  final http.Client client;
  String? _token;
  DateTime? _rateLimitedUntil;
  int? _remaining;
  DateTime? _windowResetsAt;
  bool get connected => _token != null;
  int? get remaining => _remaining;
  DateTime? get windowResetsAt => _windowResetsAt;
  void restoreBudget(int? remaining, DateTime? resetsAt) {
    if (resetsAt != null && DateTime.now().isBefore(resetsAt)) {
      _remaining = remaining;
      _windowResetsAt = resetsAt;
    }
  }

  bool get lowBudget =>
      !connected &&
      _remaining != null &&
      _remaining! <= 20 &&
      (_windowResetsAt == null || DateTime.now().isBefore(_windowResetsAt!));
  bool get budgetExhausted => lowBudget && _remaining! <= 5;
  bool get rateLimited =>
      _rateLimitedUntil != null && DateTime.now().isBefore(_rateLimitedUntil!);
  DateTime? get rateLimitedUntil => _rateLimitedUntil;
  void restoreRateLimit(DateTime? until) => _rateLimitedUntil = until;
  int _account = 0;
  set token(String? value) {
    _account++;
    _token = value;
    _rateLimitedUntil = null;
    _remaining = null;
    _windowResetsAt = null;
    _cache.clear();
    _previousSuccess.clear();
  }

  Map<String, String> get headers => {
    'Accept': 'application/vnd.github+json',
    'X-GitHub-Api-Version': '2022-11-28',
    if (_token != null) 'Authorization': 'Bearer $_token',
  };
  Future<void> validateToken(String token) async {
    final request = http.Request('GET', Uri.https('api.github.com', '/user'))
      ..followRedirects = false
      ..headers.addAll({...headers, 'Authorization': 'Bearer $token'});
    final response = await client
        .send(request)
        .timeout(const Duration(seconds: 20));
    await response.stream.listen(null).cancel();
    if (response.statusCode != 200) {
      throw GitHubException(
        'GitHub could not validate this token. Check its expiry and permissions.',
      );
    }
  }

  final Map<String, (String?, dynamic, DateTime)> _cache = {};
  final Map<int, BuildRun> _previousSuccess = {};
  Future<dynamic> get(
    String path, {
    Map<String, String>? query,
    Duration? maxAge,
    bool revalidate = false,
  }) async {
    final account = _account;
    final uri = Uri.https('api.github.com', path, query);
    final cacheKey = uri.toString();
    final cached = _cache[cacheKey];
    if (!revalidate &&
        cached != null &&
        maxAge != null &&
        DateTime.now().difference(cached.$3) < maxAge) {
      return cached.$2;
    }
    if (rateLimited) throw GitHubException(rateLimitMessage, statusCode: 429);
    if (budgetExhausted) {
      throw GitHubException(
        'GitHub requests are nearly exhausted. Try again later or connect GitHub.',
        statusCode: 429,
      );
    }
    final response = await client
        .get(
          uri,
          headers: {
            ...headers,
            if (cached?.$1 != null) 'If-None-Match': cached!.$1!,
            // A conditional request bypasses the browser's HTTP cache even
            // when Core has no ETag from this session yet.
            if (revalidate && cached?.$1 == null)
              'If-Modified-Since': 'Thu, 01 Jan 1970 00:00:00 GMT',
          },
        )
        .timeout(const Duration(seconds: 20));
    if (account != _account) {
      throw GitHubException('GitHub access changed. Refresh to retry.');
    }
    final remaining = response.headers['x-ratelimit-remaining'];
    final parsedRemaining = int.tryParse(remaining ?? '');
    final resetSeconds = int.tryParse(
      response.headers['x-ratelimit-reset'] ?? '',
    );
    if (parsedRemaining != null) _remaining = parsedRemaining;
    if (resetSeconds != null) {
      _windowResetsAt = DateTime.fromMillisecondsSinceEpoch(
        resetSeconds * 1000,
      );
    }
    final isRateLimit =
        response.statusCode == 429 ||
        (response.statusCode == 403 &&
            (remaining == '0' ||
                response.body.toLowerCase().contains('rate limit')));
    if (isRateLimit || remaining == '0') {
      final retrySeconds = int.tryParse(response.headers['retry-after'] ?? '');
      _rateLimitedUntil = retrySeconds != null
          ? DateTime.now().add(Duration(seconds: retrySeconds))
          : remaining == '0' && resetSeconds != null
          ? DateTime.fromMillisecondsSinceEpoch(resetSeconds * 1000)
          : DateTime.now().add(const Duration(minutes: 1));
    }
    if (response.statusCode == 304 && cached != null) {
      _cache[cacheKey] = (cached.$1, cached.$2, DateTime.now());
      return cached.$2;
    }
    if (response.statusCode != 200) {
      throw GitHubException(switch (response.statusCode) {
        403 || 429 when isRateLimit => rateLimitMessage,
        403 =>
          'GitHub denied access to this resource. Connect GitHub or open it in a browser.',
        404 =>
          'Repository or resource is unavailable. If it is private, connect a GitHub token with access to it.',
        401 => 'GitHub requires authentication for this resource.',
        _ =>
          'GitHub is unavailable (${response.statusCode}). Pull down to retry.',
      }, statusCode: response.statusCode);
    }
    final data = jsonDecode(response.body);
    _cache[cacheKey] = (response.headers['etag'], data, DateTime.now());
    return data;
  }

  String get rateLimitMessage => rateLimited
      ? 'GitHub rate limit reached. Try again after ${_rateLimitedUntil!.toLocal().hour.toString().padLeft(2, '0')}:${_rateLimitedUntil!.toLocal().minute.toString().padLeft(2, '0')}.'
      : 'GitHub rate limit reached. Try again later.';

  /// Resolve a release asset while the GitHub token is still in this process.
  /// The Android worker receives only GitHub's short-lived storage URL, never the
  /// token. A public release still uses its normal browser URL.
  Future<String> apkDownloadUrl(Map<String, dynamic> asset) async {
    final publicUrl = asset['browser_download_url'] as String;
    if (!connected) {
      // Rolling releases can replace an APK at the same browser URL. Key the
      // redirect cache by asset identity so a new upload cannot reuse it.
      final uri = Uri.parse(publicUrl);
      final id = asset['id'];
      if (id == null) return publicUrl;
      return uri
          .replace(
            queryParameters: {
              ...uri.queryParameters,
              'core_asset': '$id',
              if (asset['updated_at'] != null)
                'core_updated': asset['updated_at'] as String,
            },
          )
          .toString();
    }
    return signedApkUrl(asset['url'] as String? ?? '');
  }

  Future<String> signedApkUrl(String url) async {
    final account = _account;
    final apiUrl = Uri.tryParse(url);
    if (apiUrl == null ||
        apiUrl.scheme != 'https' ||
        apiUrl.host != 'api.github.com' ||
        !RegExp(
          r'^/repos/[^/]+/[^/]+/releases/assets/\d+$',
        ).hasMatch(apiUrl.path)) {
      throw GitHubException('GitHub returned an invalid APK asset link.');
    }
    final request = http.Request('GET', apiUrl)
      ..followRedirects = false
      ..headers.addAll({...headers, 'Accept': 'application/octet-stream'});
    final response = await client
        .send(request)
        .timeout(const Duration(seconds: 20));
    // Do not buffer an APK if GitHub streams the asset instead of redirecting.
    await response.stream.listen((_) {}).cancel();
    if (account != _account) {
      throw GitHubException('GitHub access changed. Refresh to retry.');
    }
    if (response.statusCode == 302 || response.statusCode == 301) {
      final target = Uri.tryParse(response.headers['location'] ?? '');
      if (target != null &&
          target.scheme == 'https' &&
          (target.host == 'release-assets.githubusercontent.com' ||
              target.host == 'objects.githubusercontent.com')) {
        return target.toString();
      }
      throw GitHubException('GitHub returned an unsafe APK download link.');
    }
    if (response.statusCode == 401 ||
        response.statusCode == 403 ||
        response.statusCode == 404) {
      throw GitHubException(
        'This APK needs GitHub access to its repository. Connect an account or token with Contents: read permission.',
        needsAccess: true,
        statusCode: response.statusCode,
      );
    }
    throw GitHubException(
      'GitHub could not prepare this APK download (${response.statusCode}). Try again.',
      statusCode: response.statusCode,
    );
  }

  static final _gitId = RegExp(r'^[0-9a-f]{40}$');

  // A web release names the branch used to create its tag. Never resolve the
  // moving branch itself. Read the manifest from the exact tagged commit.
  Future<Release?> _elementalPreview(Project p, Release release) async {
    final version = p.previewVersion(release);
    if (version == null || version.length > 32) return null;
    final row = release.json;
    final target = row['target_commitish'];
    final distribution = 'distribution/elemental-$version';
    final direct = target is String && _gitId.hasMatch(target);
    final asset = p.previewAsset(release);
    if (asset == null) return null;
    // Legacy previews published with immutable SHA targets predate manifests.
    if (direct && (compareAvailableVersion('0.5.0', version) ?? 0) < 0) {
      return release;
    }
    // Both publisher branch conventions use the same tag-pinned manifest.
    if (!direct &&
        target != distribution &&
        target != 'release/elemental-$version') {
      return null;
    }
    final name = asset['name'];

    final repo = '/repos/${p.repository}';
    final tag = release.tag;
    final ref = await get('$repo/git/ref/tags/$tag', revalidate: true);
    if (ref is! Map || ref['ref'] != 'refs/tags/$tag') return null;
    Object? object = ref['object'];
    if (object is Map && object['type'] == 'tag') {
      final id = object['sha'];
      if (id is! String || !_gitId.hasMatch(id)) return null;
      final annotation = await get('$repo/git/tags/$id');
      if (annotation is! Map ||
          annotation['sha'] != id ||
          annotation['tag'] != tag) {
        return null;
      }
      object = annotation['object'];
    }
    if (object is! Map || object['type'] != 'commit') return null;
    final sha = object['sha'];
    if (sha is! String ||
        !_gitId.hasMatch(sha) ||
        sha == '0' * 40 ||
        (direct && target != sha)) {
      return null;
    }
    if (version == '0.5.0' &&
        (sha != '94ad917cd3332637dfb45688c932f2b9ab0e972e' ||
            asset['id'] != 952208902 ||
            asset['size'] != 300097359 ||
            asset['digest'] !=
                'sha256:65985b57153cfd7ac5efa67f9e16b8fc0751718dd2fee63088928a7caf585107')) {
      return null;
    }

    final path = '$distribution.json';
    final file = await get(
      '$repo/contents/$path',
      query: {'ref': sha},
      maxAge: const Duration(hours: 1),
    );
    if (file is! Map ||
        file['type'] != 'file' ||
        file['path'] != path ||
        file['encoding'] != 'base64') {
      return null;
    }
    final encoded = file['content'];
    if (encoded is! String || encoded.length > 32768) return null;
    final bytes = base64Decode(encoded.replaceAll('\n', ''));
    if (file['size'] != bytes.length) return null;
    final manifest = jsonDecode(utf8.decode(bytes));
    if (manifest is! Map ||
        manifest['version'] != version ||
        manifest['name'] != p.name ||
        manifest['channel'] != 'Development' ||
        manifest['platform'] != 'Linux x86_64' ||
        manifest['asset'] != name ||
        manifest['size'] is! int ||
        manifest['size'] != asset['size'] ||
        manifest['digest'] != asset['digest']) {
      return null;
    }
    // Leave the cached API row intact. LinuxBuild validates the asset URLs,
    // identity, channel, limits and digest as for an immutable release.
    return Release(
      {...row, 'target_commitish': sha},
      deltaDigest: manifest['deltaDigest'] is String
          ? manifest['deltaDigest']
          : null,
    );
  }

  Future<List<Release>> releases(Project p, {bool revalidate = false}) async {
    if (p.distributionTag case final tag?) {
      final entry = await get(
        '/repos/${p.repository}/releases/tags/$tag',
        maxAge: const Duration(minutes: 2),
        revalidate: revalidate,
      );
      return parseReleases([entry], project: p);
    }
    final releases = <Release>[];
    final pageSize = p.developmentFeed ? 100 : 30;
    var page = 1;
    while (true) {
      final batch =
          await get(
                '/repos/${p.repository}/releases',
                query: {'per_page': '$pageSize', 'page': '$page'},
                maxAge: const Duration(minutes: 2),
                revalidate: revalidate,
              )
              as List;
      final rows = parseReleases(batch, project: p);
      if (p.developmentFeed) {
        // GitHub may list old tags first. Only the newest installable
        // preview matters. Never spend the remaining budget on its history.
        rows.removeWhere((r) => p.previewVersion(r)!.length > 32);
        rows.sort(
          (a, b) => compareAvailableVersion(
            p.previewVersion(a)!,
            p.previewVersion(b)!,
          )!,
        );
        for (final release in rows) {
          try {
            final preview = await _elementalPreview(p, release);
            if (preview != null) return [preview];
          } on FormatException {
            // Ignore a malformed manifest without hiding other valid builds.
          } on GitHubException catch (e) {
            if (e.statusCode != 404 && e.statusCode != 422) rethrow;
          }
        }
      } else {
        releases.addAll(rows);
      }
      if (batch.length < pageSize) break;
      page++;
    }
    if (p.developmentFeed) return [];
    releases.sort((a, b) => b.date.compareTo(a.date));
    // A busy dev channel can still push the stable release out of the feed.
    if (releases.isNotEmpty && !releases.any((r) => !r.dev)) {
      try {
        releases.addAll(
          parseReleases([
            await get(
                  '/repos/${p.repository}/releases/latest',
                  maxAge: const Duration(minutes: 2),
                  revalidate: revalidate,
                )
                as Map<String, dynamic>,
          ], project: p),
        );
      } on GitHubException catch (e) {
        if (e.statusCode != 404) rethrow;
      }
    }
    return releases;
  }

  Future<List<BuildRun>> runs(Project p, {bool revalidate = false}) async {
    if (p.developmentFeed) return [];
    final data =
        await get(
              '/repos/${p.repository}/actions/runs',
              query: {'per_page': '100', 'branch': ?p.distributionBranch},
              maxAge: const Duration(seconds: 30),
              revalidate: revalidate,
            )
            as Map<String, dynamic>;
    final all = (data['workflow_runs'] as List).cast<Map<String, dynamic>>();
    final history = all.map(BuildRun.new).where(p.includesRun).toList();
    for (final run in latestWorkflows(history)) {
      final previous = all.where(
        (candidate) =>
            candidate['workflow_id'] == run.workflowId &&
            candidate['head_branch'] == run.branch &&
            candidate['conclusion'] == 'success' &&
            candidate['id'] != run.id,
      );
      if (previous.isNotEmpty) {
        _previousSuccess[run.id] = BuildRun(previous.first);
      }
    }
    return history;
  }

  Future<List<ProjectCommit>> commits(
    Project p, {
    String? ref,
    bool dev = false,
    int page = 1,
    bool revalidate = false,
  }) async {
    if (p.developmentFeed) return [];
    if (p.distributionSha case final sha?) {
      if (page != 1 || dev != p.distributionDev) return [];
      final data = await get(
        '/repos/${p.repository}/commits/$sha',
        maxAge: const Duration(minutes: 30),
        revalidate: revalidate,
      );
      if (data is! Map<String, dynamic> || data['sha'] != sha) return [];
      return [ProjectCommit(project: p, json: data, dev: dev)];
    }
    final query = {'per_page': '5', 'page': '$page'};
    if (ref != null) query['sha'] = ref;
    final data =
        await get(
              '/repos/${p.repository}/commits',
              query: query,
              maxAge: dev
                  ? const Duration(minutes: 2)
                  : const Duration(minutes: 30),
              revalidate: revalidate,
            )
            as List;
    return data
        .cast<Map<String, dynamic>>()
        .map((json) => ProjectCommit(project: p, json: json, dev: dev))
        .toList();
  }

  Future<List<BuildJob>> jobs(Project p, BuildRun run) async {
    final jobs = <BuildJob>[];
    var page = 1;
    while (true) {
      final data =
          await get(
                '/repos/${p.repository}/actions/runs/${run.id}/jobs',
                query: {'per_page': '100', 'page': '$page'},
                maxAge: run.status == BuildStatus.running
                    ? const Duration(seconds: 30)
                    : const Duration(minutes: 30),
              )
              as Map<String, dynamic>;
      final batch = (data['jobs'] as List).cast<Map<String, dynamic>>();
      jobs.addAll(batch.map(BuildJob.new));
      if (batch.length < 100) break;
      page++;
    }
    return jobs;
  }

  Future<BuildRun?> previousSuccessfulRun(Project p, BuildRun run) async {
    if (_previousSuccess[run.id] case final previous?) return previous;
    final data =
        await get(
              '/repos/${p.repository}/actions/workflows/${run.workflowId}/runs',
              query: {
                'status': 'success',
                'per_page': '10',
                if (run.branch.isNotEmpty) 'branch': run.branch,
              },
            )
            as Map<String, dynamic>;
    for (final json
        in (data['workflow_runs'] as List).cast<Map<String, dynamic>>()) {
      if (json['id'] != run.id) return BuildRun(json);
    }
    return null;
  }

  Future<String> logs(Project p, BuildRun run) async {
    final output = StringBuffer(
      '${p.repository} • ${run.title}\n${run.branch} • ${run.sha}\n${run.url}\n\n',
    );
    var page = 1;
    while (true) {
      // A separate URI is used here because pagination is query data.
      final response = await client
          .get(
            Uri.https(
              'api.github.com',
              '/repos/${p.repository}/actions/runs/${run.id}/jobs',
              {'per_page': '100', 'page': '$page'},
            ),
            headers: headers,
          )
          .timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) {
        throw GitHubException(
          'Logs unavailable. Open this build on GitHub.',
          needsAccess: response.statusCode == 401 || response.statusCode == 403,
        );
      }
      final jobs = (jsonDecode(response.body)['jobs'] as List)
          .cast<Map<String, dynamic>>();
      for (final job in jobs) {
        if (job['status'] != 'completed') {
          throw GitHubException(
            'Wait for all jobs to finish before copying the full log.',
          );
        }
        // Signed storage links can expire. Request a fresh link once if the
        // storage host rejects one; never send the GitHub token to that host.
        http.Response? log;
        for (var attempt = 0; attempt < 2; attempt++) {
          final request =
              http.Request(
                  'GET',
                  Uri.https(
                    'api.github.com',
                    '/repos/${p.repository}/actions/jobs/${job['id']}/logs',
                  ),
                )
                ..headers.addAll({...headers, 'Cache-Control': 'no-cache'})
                ..followRedirects = false;
          final redirect = await http.Response.fromStream(
            await client.send(request).timeout(const Duration(seconds: 30)),
          );
          if (redirect.statusCode == 200) {
            log = redirect;
            break;
          }
          if (redirect.statusCode != 302 && redirect.statusCode != 307) {
            if (redirect.statusCode == 401 ||
                redirect.statusCode == 403 ||
                redirect.statusCode == 404) {
              throw GitHubException(
                'GitHub could not access this job log. Check that your token has Actions: read permission for this repository.',
                needsAccess: true,
                statusCode: redirect.statusCode,
              );
            }
            throw GitHubException(
              'GitHub could not prepare this job log (${redirect.statusCode}). Open the build on GitHub.',
              statusCode: redirect.statusCode,
            );
          }
          final location = Uri.tryParse(redirect.headers['location'] ?? '');
          if (location == null || location.scheme != 'https') {
            throw GitHubException('GitHub returned an invalid log link.');
          }
          log = await client.get(location).timeout(const Duration(seconds: 30));
          if (log.statusCode == 200) break;
          if (attempt == 0 && {401, 403, 410}.contains(log.statusCode)) {
            continue;
          }
          throw GitHubException(
            'GitHub log storage returned ${log.statusCode}. Retry or open this build on GitHub.',
            statusCode: log.statusCode,
          );
        }
        output.writeln('===== ${job['name']} =====\n${log!.body}\n');
      }
      if (jobs.isEmpty && page == 1) {
        throw GitHubException('No job logs are available yet.');
      }
      if (jobs.length < 100) break;
      page++;
    }
    return output.toString();
  }

  void dispose() => client.close();
}
