class Project {
  const Project({
    required this.id,
    required this.name,
    required this.description,
    required this.repository,
    this.category = 'Other',
    this.icon,
    this.website,
    this.windowsAsset,
    this.linuxX64,
    this.gameDelivery,
    this.devSingleApkName,
    this.singleApkAbis = const [],
    this.packageId,
    this.devPackageId,
  });
  final String id, name, description, repository;
  final String category;
  final String? icon, website, packageId, devPackageId;
  String? get safeWebsite {
    final url = website;
    if (url == null || RegExp(r'[\s\\\x00-\x1f\x7f]').hasMatch(url)) {
      return null;
    }
    final uri = Uri.tryParse(url);
    if (uri == null ||
        !const {'https', 'http'}.contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.authority.contains('@') ||
        uri.userInfo.isNotEmpty ||
        uri.host.contains('%') ||
        uri.port < 1 ||
        uri.port > 65535) {
      return null;
    }
    return url;
  }

  final String? windowsAsset;
  final Map<String, dynamic>? linuxX64;
  final Map<String, dynamic>? gameDelivery;
  // A Linux binary can be public while mobile and other platforms stay private.
  Project get linuxLibraryProject {
    if (id == 'gram' && repository == 'khonager/gram') {
      return Project(
        id: id,
        name: name,
        category: category,
        icon: icon,
        description: description,
        repository: repository,
        linuxX64: {
          'schema': 1,
          'private': true,
          'catalogDevelopment': true,
          'asset': 'Gram-{version}-Linux-x86_64.tar.gz',
          'executable': 'Gram-Linux/Gram.x86_64',
          'files': ['Gram-Linux/Gram.pck'],
        },
      );
    }
    if (id != 'glowferry' || repository != 'khonager/core') return this;
    return Project(
      id: id,
      name: name,
      category: category,
      icon: icon,
      description: description,
      repository: repository,
      linuxX64: {
        'schema': 1,
        'private': false,
        'catalogDevelopment': true,
        'asset': 'Glowferry-{version}-Linux-x86_64.tar.gz',
        'executable': 'Glowferry-Linux/Glowferry.x86_64',
        'files': [
          'Glowferry-Linux/Glowferry.pck',
          'Glowferry-Linux/Ring.json',
          'Glowferry-Linux/Lime-Quay.json',
        ],
      },
    );
  }

  Project get linuxReleaseProject {
    final revision = linuxX64?['publicRevision'];
    if (revision is! Map) return this;
    return Project(
      id: id,
      name: name,
      description: description,
      repository: 'khonager/core',
      linuxX64: {...linuxX64!, 'private': false, 'distribution': revision},
    );
  }

  // Only route Windows to the public release when both desktop pins agree.
  Project get windowsReleaseProject {
    final revision = linuxX64?['publicRevision'];
    final windows = gameDelivery?['windowsX64'];
    if (id == 'pocket-parade' &&
        repository == 'khonager/core' &&
        windows is Map) {
      return Project(
        id: id,
        name: name,
        category: category,
        icon: icon,
        description:
            'A local party game for two to six players on one computer.',
        repository: repository,
        gameDelivery: {'windowsX64': windows},
      );
    }
    if (revision is! Map ||
        windows is! Map ||
        windows['tag'] != revision['tag'] ||
        windows['sha'] != revision['sha']) {
      return this;
    }
    return Project(
      id: id,
      name: name,
      description: description,
      category: category,
      icon: icon,
      repository: 'khonager/core',
      linuxX64: linuxReleaseProject.linuxX64,
      gameDelivery: {'windowsX64': windows},
    );
  }

  bool get developmentFeed =>
      repository == 'khonager/core' &&
      id == 'elemental' &&
      linuxX64?['developmentFeed'] is Map &&
      linuxX64?['private'] == false;
  static final _previewTag = RegExp(
    r'^elemental-((?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*))-dev\.1$',
  );

  String? previewVersion(Release release) =>
      developmentFeed && release.dev && release.json['draft'] == false
      ? _previewTag.firstMatch(release.tag)?.group(1)
      : null;

  // Discovery must not stop at a release the installer would reject.
  Map? previewAsset(Release release) {
    final version = previewVersion(release);
    if (version == null || version.length > 32) return null;
    final feed = linuxX64!['developmentFeed'] as Map;
    final tag = release.tag;
    final assets = release.json['assets'];
    if (assets is! List ||
        release.json['html_url'] != '$githubUrl/releases/tag/$tag' ||
        (compareAvailableVersion(feed['version'], version) ?? -1) < 0) {
      return null;
    }
    final name = linuxPath(linuxX64!['asset'], version);
    final asset = assets
        .whereType<Map>()
        .where((a) => a['name'] == name)
        .singleOrNull;
    if (asset == null) return null;
    final id = asset['id'], size = asset['size'], digest = asset['digest'];
    if (id is! int ||
        id <= 0 ||
        size is! int ||
        size <= 0 ||
        size > 512 * 1024 * 1024 ||
        digest is! String ||
        !RegExp(r'^sha256:[0-9a-f]{64}$').hasMatch(digest) ||
        asset['state'] != 'uploaded' ||
        asset['url'] !=
            'https://api.github.com/repos/$repository/releases/assets/$id' ||
        asset['browser_download_url'] !=
            '$githubUrl/releases/download/$tag/$name' ||
        (version == feed['version'] &&
            (digest != feed['digest'] || size != feed['size']))) {
      return null;
    }
    return asset;
  }

  // The archive's folder and filename use v0.3 for semantic version 0.3.0.
  String linuxPath(String template, String version) {
    if (!developmentFeed) return template;
    final label = version.endsWith('.0')
        ? version.substring(0, version.length - 2)
        : version;
    return template.replaceAll('{version}', label);
  }

  bool get hasNativePreview =>
      linuxX64?['catalogDevelopment'] == true ||
      developmentFeed ||
      linuxX64?['nativeTar'] is Map ||
      linuxX64?['nativeZip'] is Map;
  final String? devSingleApkName;
  final List<String> singleApkAbis;

  // A verified Development filename is not evidence about other builds.
  List<String> apkAbisFor(Release release) {
    if (devSingleApkName != null &&
        (!release.dev ||
            release.apks.singleOrNull?['name'] != devSingleApkName)) {
      return const [];
    }
    return singleApkAbis;
  }

  String? get windowsDownload => windowsAsset == null
      ? null
      : '$githubUrl/releases/download/$windowsAsset';
  String get githubUrl => 'https://github.com/$repository';
  // A shared distribution repository has one independent history per game.
  Map? get distribution => repository == 'khonager/core'
      ? (linuxX64?['distribution'] ??
                gameDelivery?['androidPreview'] ??
                (id == 'pocket-parade' ? (gameDelivery?['windowsX64']) : null))
            as Map?
      : null;
  // A private desktop game may also share its repo with another app.
  // Keep its pinned history separate without routing it to public downloads.
  Map? get _history {
    final tar = linuxX64?['nativeTar'];
    return tar is Map && tar['branch'] is String ? tar : distribution;
  }

  bool get distributionDev =>
      _history != null && (linuxX64 == null || hasNativePreview);
  String? get distributionTag => _history?['tag'] as String?;
  String? get distributionSha => _history?['sha'] as String?;
  String? get distributionBranch =>
      _history?['branch'] as String? ??
      (distributionTag == null ? null : 'distribution/$distributionTag');
  String get activityKey => developmentFeed
      ? id
      : distributionTag == null
      ? repository
      : '$repository#$distributionTag';
  String get sourceUrl =>
      distributionTag == null ? githubUrl : '$githubUrl/tree/$distributionTag';

  bool includesRun(BuildRun run) => developmentFeed
      ? false
      : distributionBranch != null
      ? run.branch == distributionBranch
      : switch (repository) {
          'khonager/core' => !run.branch.startsWith('distribution/'),
          'khonager/Riverfold' => !run.branch.startsWith('native/'),
          _ => true,
        };

  bool includesRelease(Release release) => developmentFeed
      ? previewVersion(release) != null
      : distributionTag != null
      ? release.dev == distributionDev &&
            release.tag == distributionTag &&
            release.json['target_commitish'] == distributionSha
      : switch (repository) {
          'khonager/core' => !RegExp(
            r'^[a-z][a-z0-9_-]*-\d+\.\d+\.\d+(?:-[a-z0-9.]+)?$',
          ).hasMatch(release.tag),
          'khonager/Riverfold' => !release.tag.startsWith('native-v'),
          _ => true,
        };

  factory Project.fromJson(Map<String, dynamic> j) {
    final repo = j['repository'] as String;
    if (!RegExp(r'^[\w.-]+/[\w.-]+$').hasMatch(repo)) {
      throw const FormatException('Invalid catalog repository');
    }
    return Project(
      id: j['id'] as String,
      name: j['name'] as String,
      description: j['description'] as String,
      repository: repo,
      category: j['category'] as String? ?? 'Other',
      icon: j['icon'] as String?,
      website: j['website'] as String?,
      windowsAsset: j['windowsAsset'] as String?,
      linuxX64: j['linuxX64'] as Map<String, dynamic>?,
      gameDelivery: j['gameDelivery'] as Map<String, dynamic>?,
      devSingleApkName: j['devSingleApkName'] as String?,
      singleApkAbis: (j['singleApkAbis'] as List?)?.cast<String>() ?? const [],
      packageId: j['packageId'] as String?,
      devPackageId: j['devPackageId'] as String?,
    );
  }
}

class ProjectCommit {
  ProjectCommit({required this.project, required this.json, this.dev = false});
  final Project project;
  final Map<String, dynamic> json;
  final bool dev;

  String get title =>
      ((json['commit'] as Map<String, dynamic>)['message'] as String? ?? '')
          .split('\n')
          .first;
  String get url => json['html_url'] as String;
  String get fullSha => json['sha'] as String;
  String get sha => fullSha.substring(0, fullSha.length.clamp(0, 7));
  DateTime get date {
    final commit = json['commit'] as Map<String, dynamic>;
    final committer = commit['committer'] as Map<String, dynamic>?;
    final author = commit['author'] as Map<String, dynamic>?;
    return DateTime.tryParse(
          (committer?['date'] ?? author?['date']) as String? ?? '',
        ) ??
        DateTime(1970);
  }
}

final _sourceSha = RegExp(r'^[0-9a-f]{40}$');

/// Require a contiguous path to the installed row. Mixed pages after a
/// force push and interleaved merge histories may have no single boundary.
int? installedBoundary(List<ProjectCommit> rows, String? sha) {
  if (sha == null || !_sourceSha.hasMatch(sha)) return null;
  for (var i = 0; i < rows.length; i++) {
    final row = rows[i];
    if (row.fullSha == sha) return i == 0 ? null : i;
    if (i + 1 == rows.length || !_sourceSha.hasMatch(row.fullSha)) return null;
    final parents = row.json['parents'];
    if (parents is! List ||
        !parents.any((p) => p is Map && p['sha'] == rows[i + 1].fullSha)) {
      return null;
    }
  }
  return null;
}

/// A rolling tag may disappear on the next refresh. Remember only a
/// verified digest/source pair, never the tag or the download intent.
String? installedSource(
  Iterable<Release> releases,
  bool dev,
  String digest,
  String? saved, {
  String? repository,
  String? installedVersion,
}) {
  if (!RegExp(r'^sha256:[0-9a-f]{64}$').hasMatch(digest)) return null;
  final sources = <String>{};
  final previous = saved?.split(':').last;
  if (previous != null &&
      saved == '$digest:$previous' &&
      _sourceSha.hasMatch(previous)) {
    sources.add(previous);
  }
  for (final release in releases) {
    if (release.dev != dev || !release.apks.any((a) => a['digest'] == digest)) {
      continue;
    }
    final target = release.json['target_commitish'];
    if (repository == 'khonager/TipStroke' && dev && release.tag == 'dev') {
      // The publisher replaces the asset before editing the rolling notes.
      // Require the exact installed version as well as the asset digest.
      final match = RegExp(
        r'^Version: (\d+\.\d+\.\d+-dev\.\d+)\n\nLatest dev build from ([0-9a-f]{40})\.$',
      ).firstMatch(release.notes);
      if (match == null || match[1] != installedVersion) return null;
      sources.add(match[2]!);
      if (target is String && _sourceSha.hasMatch(target)) sources.add(target);
    } else {
      if (target is! String || !_sourceSha.hasMatch(target)) return null;
      sources.add(target);
    }
  }
  return sources.length == 1 ? sources.single : null;
}

enum BuildStatus { unknown, running, success, failure, cancelled }

class BuildRun {
  BuildRun(this.json);
  final Map<String, dynamic> json;
  int get id => json['id'] as int;
  int get workflowId => json['workflow_id'] as int;
  String get title => json['name'] as String? ?? 'Build';
  String get branch => json['head_branch'] as String? ?? '';
  String get fullSha => json['head_sha'] as String? ?? '';
  String get sha => fullSha.substring(0, fullSha.length.clamp(0, 7));

  // Omit embedded repository, actor and commit payloads from local storage.
  Map<String, dynamic> toCache() => {
    for (final key in const [
      'id',
      'workflow_id',
      'path',
      'head_sha',
      'head_branch',
      'name',
      'html_url',
      'status',
      'conclusion',
      'run_started_at',
      'updated_at',
    ])
      key: json[key],
  };

  String get url => json['html_url'] as String;
  DateTime? get startedAt =>
      DateTime.tryParse(json['run_started_at'] as String? ?? '');
  DateTime? get completedAt =>
      DateTime.tryParse(json['updated_at'] as String? ?? '');
  Duration? elapsedAt(DateTime now) {
    final start = startedAt;
    if (json['status'] != 'in_progress' || start == null) return null;
    return now.isBefore(start) ? Duration.zero : now.difference(start);
  }

  double? estimatedProgress(DateTime now, Duration? expected) {
    if (status == BuildStatus.success) return 1;
    final elapsed = elapsedAt(now);
    if (elapsed == null ||
        expected == null ||
        expected <= Duration.zero ||
        elapsed >= expected) {
      return null;
    }
    return elapsed.inMicroseconds / expected.inMicroseconds;
  }

  BuildStatus get status {
    if (json['status'] != 'completed') return BuildStatus.running;
    return switch (json['conclusion']) {
      'success' => BuildStatus.success,
      'failure' ||
      'timed_out' ||
      'action_required' ||
      'startup_failure' => BuildStatus.failure,
      'cancelled' || 'skipped' || 'neutral' || 'stale' => BuildStatus.cancelled,
      _ => BuildStatus.unknown,
    };
  }

  String get label => switch (status) {
    BuildStatus.running =>
      json['status'] == 'queued' ? 'Build queued' : 'Build running',
    BuildStatus.success => 'Build passed',
    BuildStatus.failure => 'Build failed',
    BuildStatus.cancelled => 'Build ${json['conclusion']}',
    BuildStatus.unknown => 'Build status unknown',
  };
}

class BuildStep {
  BuildStep(this.json);
  final Map<String, dynamic> json;
  String get name => json['name'] as String? ?? 'Step';
  int get number => json['number'] as int? ?? 0;
  String get status => json['status'] as String? ?? 'queued';
  String? get conclusion => json['conclusion'] as String?;
  DateTime? get startedAt =>
      DateTime.tryParse(json['started_at'] as String? ?? '');
  DateTime? get completedAt =>
      DateTime.tryParse(json['completed_at'] as String? ?? '');
  Duration? get duration {
    final start = startedAt, end = completedAt;
    if (start == null || end == null || end.isBefore(start)) return null;
    return end.difference(start);
  }

  bool get done => status == 'completed';
  bool get failed =>
      done &&
      {
        'failure',
        'timed_out',
        'action_required',
        'startup_failure',
      }.contains(conclusion);
}

class BuildJob {
  BuildJob(this.json);
  final Map<String, dynamic> json;
  String get name => json['name'] as String? ?? 'Job';
  DateTime? get startedAt =>
      DateTime.tryParse(json['started_at'] as String? ?? '');
  DateTime? get completedAt =>
      DateTime.tryParse(json['completed_at'] as String? ?? '');
  List<BuildStep> get steps => (json['steps'] as List? ?? [])
      .cast<Map<String, dynamic>>()
      .map(BuildStep.new)
      .toList();
}

class BuildDetails {
  BuildDetails({
    required this.jobs,
    this.previousJobs = const [],
    this.previousRun,
  });
  final List<BuildJob> jobs, previousJobs;
  final BuildRun? previousRun;
  List<(BuildJob, BuildStep)> get steps => [
    for (final job in jobs)
      for (final step in job.steps) (job, step),
  ];
  (BuildJob, BuildStep)? get failedStep {
    for (final pair in steps) {
      if (pair.$2.failed) return pair;
    }
    return null;
  }

  BuildJob? get failedJob {
    for (final job in jobs) {
      if ({
        'failure',
        'timed_out',
        'action_required',
        'startup_failure',
      }.contains(job.json['conclusion'])) {
        return job;
      }
    }
    return null;
  }

  (BuildJob, BuildStep)? get activeStep {
    for (final pair in steps) {
      if (pair.$2.status == 'in_progress') return pair;
    }
    return null;
  }

  Duration? previousStepDuration(BuildJob job, BuildStep step) {
    for (final previousJob in previousJobs) {
      if (previousJob.name != job.name) continue;
      for (final previousStep in previousJob.steps) {
        if (previousStep.number == step.number &&
            previousStep.name == step.name) {
          return previousStep.duration;
        }
      }
    }
    return null;
  }

  Duration? get previousTotalDuration {
    final runStart = previousRun?.startedAt;
    final runEnd = previousRun?.completedAt;
    if (runStart != null && runEnd != null && runEnd.isAfter(runStart)) {
      return runEnd.difference(runStart);
    }
    final starts = previousJobs.map((j) => j.startedAt).whereType<DateTime>();
    final ends = previousJobs.map((j) => j.completedAt).whereType<DateTime>();
    if (starts.isEmpty || ends.isEmpty) return null;
    final start = starts.reduce((a, b) => a.isBefore(b) ? a : b);
    final end = ends.reduce((a, b) => a.isAfter(b) ? a : b);
    return end.isAfter(start) ? end.difference(start) : null;
  }
}

/// Semantic precedence of the available version relative to the installed one.
int? compareAvailableVersion(String installed, String available) {
  final pattern = RegExp(
    r'^v?(\d+)\.(\d+)\.(\d+)(?:-([0-9A-Za-z.-]+))?(?:\+[0-9A-Za-z.-]+)?$',
  );
  final old = pattern.firstMatch(installed);
  final next = pattern.firstMatch(available);
  if (old == null || next == null) return null;
  for (var i = 1; i <= 3; i++) {
    final comparison = BigInt.parse(
      next.group(i)!,
    ).compareTo(BigInt.parse(old.group(i)!));
    if (comparison != 0) return comparison.sign;
  }
  final oldPre = old.group(4), nextPre = next.group(4);
  if (oldPre == null) return nextPre == null ? 0 : -1;
  if (nextPre == null) return 1;
  final oldParts = oldPre.split('.'), nextParts = nextPre.split('.');
  for (var i = 0; i < oldParts.length && i < nextParts.length; i++) {
    final a = BigInt.tryParse(oldParts[i]), b = BigInt.tryParse(nextParts[i]);
    final comparison = a != null && b != null
        ? b.compareTo(a)
        : a != null
        ? 1
        : b != null
        ? -1
        : nextParts[i].compareTo(oldParts[i]);
    if (comparison != 0) return comparison.sign;
  }
  return nextParts.length.compareTo(oldParts.length);
}

class Release {
  Release(this.json, {this.previewVersion, this.deltaDigest});
  final String? deltaDigest;
  final String? previewVersion;
  final Map<String, dynamic> json;
  String get tag => json['tag_name'] as String;
  String get notes => json['body'] as String? ?? '';

  /// Publishers may use a rolling tag but include the APK version in notes.
  String? get version {
    if (previewVersion != null) return previewVersion;
    const pattern = r'\d+\.\d+\.\d+(?:[-+][0-9A-Za-z.+-]+)?';
    final native = RegExp(r'^native-v(\d+\.\d+\.\d+)$').firstMatch(tag);
    if (native != null) return native[1];
    final tagVersion = RegExp('^v?($pattern)\$').firstMatch(tag);
    if (tagVersion != null) return tagVersion.group(1);
    final documented = RegExp(
      '^Version: *`?v?($pattern)`? *\$',
      multiLine: true,
      caseSensitive: false,
    ).firstMatch(notes);
    if (documented != null) return documented.group(1);
    // A whole version at the end of a release title (e.g. Trans 1.0.0-dev.2).
    return RegExp(
      '(?:^| )v?($pattern)\$',
    ).firstMatch(json['name'] as String? ?? '')?.group(1);
  }

  String installLabel(String? installed) {
    if (installed == null) return 'Install';
    final target = version;
    if (target != null) {
      if (target == installed.replaceFirst(RegExp(r'^v'), '')) {
        return 'Reinstall';
      }
      final order = compareAvailableVersion(installed, target);
      if (order != null && order != 0) {
        return order > 0 ? 'Upgrade' : 'Downgrade';
      }
    }
    return 'Install this version';
  }

  String get versionLabel =>
      version == tag.replaceFirst(RegExp(r'^v'), '') ? tag : version ?? tag;

  String get url => json['html_url'] as String;
  bool get dev => json['prerelease'] == true;
  DateTime get date {
    var latest =
        DateTime.tryParse(json['published_at'] as String? ?? '') ??
        DateTime(1970);
    if (dev) {
      // Rolling prereleases keep their original publication time when an APK
      // is replaced. The asset timestamp reflects the build users can install.
      for (final apk in apks) {
        final uploaded = DateTime.tryParse(apk['updated_at'] as String? ?? '');
        if (uploaded != null && uploaded.isAfter(latest)) latest = uploaded;
      }
    }
    return latest;
  }

  List<Map<String, dynamic>> get apks => (json['assets'] as List? ?? [])
      .cast<Map<String, dynamic>>()
      .where((a) => (a['name'] as String).toLowerCase().endsWith('.apk'))
      .toList();

  static final _apkAbi = RegExp(
    r'(?:^|[._-])(arm64[-_]v8a|aarch64|arm64|armeabi[-_]v7a|armv7a?|x86[-_]64|amd64|x64|x86|riscv64)(?=[._-])',
  );
  static final _universalApk = RegExp(r'(?:^|[._-])universal(?=[._-])');

  /// Ranks known APKs by Android's ABI order, then universal and unknown APKs.
  List<Map<String, dynamic>> matchingApks(
    List<String> supportedAbis, {
    bool allowUnknown = false,
    List<String> singleApkAbis = const [],
  }) {
    final matches = <Map<String, dynamic>>[];
    var bestRank = supportedAbis.length + 1;
    final files = apks;
    for (final apk in files) {
      final name = (apk['name'] as String).toLowerCase();
      final abi = switch (_apkAbi.firstMatch(name)?.group(1)) {
        'aarch64' || 'arm64' || 'arm64_v8a' => 'arm64-v8a',
        'armv7' || 'armv7a' || 'armeabi_v7a' => 'armeabi-v7a',
        'amd64' || 'x64' || 'x86-64' => 'x86_64',
        final abi => abi,
      };
      final rank = switch (abi) {
        // A missing ABI list cannot make an explicitly targeted APK universal.
        final abi? => supportedAbis.indexOf(abi),
        null when _universalApk.hasMatch(name) => supportedAbis.length,
        // A catalog entry can declare the ABIs bundled in a single APK.
        // Never apply it to a split release or override an explicit ABI.
        null when files.length == 1 && singleApkAbis.isNotEmpty =>
          supportedAbis.any(singleApkAbis.contains) ? supportedAbis.length : -1,
        _ when allowUnknown => supportedAbis.length + 1,
        _ => -1,
      };
      if (rank < 0 || rank > bestRank) continue;
      if (rank < bestRank) {
        matches.clear();
        bestRank = rank;
      }
      matches.add(apk);
    }
    return matches;
  }
}

List<Release> parseReleases(List<dynamic> data, {Project? project}) =>
    data
        .cast<Map<String, dynamic>>()
        .where((r) => r['draft'] != true)
        .map(
          (row) => Release(
            row,
            previewVersion: project?.distribution?['versionName'] as String?,
          ),
        )
        .where((r) => project == null || project.includesRelease(r))
        // Pantheon publishes emulator APKs and channel manifests together.
        .where(
          (r) =>
              !(RegExp(
                    r'^linux-(?:un)?stable(?:-[0-9a-f]{40})?$',
                  ).hasMatch(r.tag) &&
                  (r.json['assets'] as List? ?? []).any(
                    (a) => a['name'] == 'tipstroke.json',
                  )),
        )
        // Dedicated desktop previews must not replace the Android dev channel.
        .where((r) => !r.tag.startsWith('core-linux-v'))
        .where((r) => !r.tag.startsWith('windows-') || r.apks.isNotEmpty)
        .toList()
      ..sort((a, b) => b.date.compareTo(a.date));

// GitHub returns newest first. A retry supersedes only its own workflow.
List<BuildRun> latestWorkflows(Iterable<BuildRun> history) {
  final seen = <int>{};
  return history.where((run) => seen.add(run.workflowId)).toList();
}

enum BuildTarget {
  android({'android', 'apk', 'aab'}),
  windows({'windows', 'win', 'win64', 'exe', 'msix'}),
  linux({'linux', 'appimage', 'deb'}),
  web({'web', 'hosting', 'pages'});

  const BuildTarget(this.keywords);
  final Set<String> keywords;
}

/// GitHub lists runs newest first. Keep that order for ties and unknown names.
BuildRun? primaryBuild(
  List<BuildRun> runs,
  BuildTarget target, {
  required bool dev,
  bool allowFallback = true,
}) {
  BuildRun? best;
  var bestScore = -1;
  for (final run in runs) {
    final path = (run.json['path'] as String? ?? '').split('/').last;
    final words = '${run.title} $path'
        .toLowerCase()
        .split(RegExp('[^a-z0-9]+'))
        .toSet();
    bool has(Set<String> terms) => terms.any(words.contains);
    final matches = has(target.keywords);
    final platformSpecific =
        BuildTarget.values.any((t) => has(t.keywords)) ||
        has(const {'ios', 'macos', 'testflight'});
    final checks = has(const {
      'verify',
      'check',
      'checks',
      'quality',
      'lint',
      'test',
      'tests',
      'review',
      'diagnostics',
    });
    if (checks || (!matches && platformSpecific)) continue;

    final development = has(const {
      'dev',
      'development',
      'unstable',
      'nightly',
      'beta',
    });
    final stable = has(const {'stable', 'production', 'prod'});
    final packages = has(const {
      'release',
      'publish',
      'package',
      'apk',
      'installer',
      'deploy',
    });
    final builds = has(const {'build', 'app', 'apps', 'desktop'});

    // Some mobile workflows use neutral names like "Core app" or "Release Stable".
    var score =
        (matches ? 4 : 0) +
        (packages
            ? 3
            : builds
            ? 2
            : 0);
    if (dev ? development : stable) score += 4;
    if (dev ? stable : development) score -= 4;
    if (score > bestScore) {
      best = run;
      bestScore = score;
    }
  }
  return best ?? (allowFallback ? runs.firstOrNull : null);
}

BuildStatus _workflowStatus(List<BuildRun> runs) {
  if (runs.isEmpty) return BuildStatus.unknown;
  if (runs.any((r) => r.status == BuildStatus.failure)) {
    return BuildStatus.failure;
  }
  if (runs.any((r) => r.status == BuildStatus.running)) {
    return BuildStatus.running;
  }
  if (runs.every((r) => r.status == BuildStatus.success)) {
    return BuildStatus.success;
  }
  if (runs.any((r) => r.status == BuildStatus.unknown)) {
    return BuildStatus.unknown;
  }
  return BuildStatus.cancelled;
}

class ProjectState {
  bool cachedRuns = false, cachedReleases = false;
  List<Release> releases = [];
  List<BuildRun> recentRuns = [];
  List<BuildRun> get runs => latestWorkflows(recentRuns);
  DateTime? checked;
  String? releaseError, buildError;
  bool loading = false;
  final buildDetails = <int, BuildDetails>{};
  final buildDetailsLoading = <int>{};
  final buildDetailsErrors = <int, String>{};
  Release? latest(bool dev) {
    for (final release in releases) {
      if (release.dev == dev) return release;
    }
    return null;
  }

  /// Compare immutable release identities, never arithmetic version gaps.
  int? versionsBehind(
    String installed,
    bool dev, {
    Iterable<Release>? history,
  }) {
    String normalize(String value) =>
        value.startsWith('v') ? value.substring(1) : value;
    final version = normalize(installed);
    // Rolling tags cannot identify which APK is installed.
    if (!RegExp(r'^\d+\.\d+\.\d+(?:[-+][0-9A-Za-z.+-]+)?$').hasMatch(version)) {
      return null;
    }
    final channel = (history ?? releases).where((r) => r.dev == dev).toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    final tags = channel.map((r) => r.version ?? r.tag).toSet().toList();
    final index = tags.indexOf(version);
    return index < 0 ? null : index;
  }

  String versionSummary(
    String? installed,
    bool dev, {
    Iterable<Release>? history,
  }) {
    final release = (history ?? releases)
        .where((r) => r.dev == dev)
        .firstOrNull;
    final parts = <String>[
      if (installed != null) 'Installed $installed',
      if (release != null) 'Latest ${release.versionLabel}',
    ];
    if (installed != null) {
      final behind = versionsBehind(installed, dev, history: history);
      parts.add(switch (behind) {
        null when release == null =>
          checked == null
              ? 'Release version not checked'
              : 'No matching release in this channel',
        null when release?.version == null => 'Release has no version number',
        null => switch (compareAvailableVersion(installed, release!.version!)) {
          final int order when order > 0 => 'Update available',
          final int order when order < 0 => 'Installed version is newer',
          0 => 'Same version, different build',
          _ => 'Installed version has no comparable number',
        },
        0 => 'Up to date',
        1 => '1 version behind',
        _ => '$behind versions behind',
      });
    }
    if (releaseError != null || checked == null && releases.isNotEmpty) {
      parts.add('Saved release data');
    }
    return parts.isEmpty ? 'Release version not checked' : parts.join(' · ');
  }

  BuildStatus get status =>
      buildError != null ? BuildStatus.unknown : _workflowStatus(runs);

  BuildStatus commitStatus(ProjectCommit commit, BuildTarget target) {
    if (buildError != null) return BuildStatus.unknown;
    final primary = primaryBuild(
      runs,
      target,
      dev: commit.dev,
      allowFallback: false,
    );
    if (primary == null) return BuildStatus.unknown;
    // Newest first, so a retry supersedes an older result for this commit.
    return recentRuns
            .where(
              (run) =>
                  run.workflowId == primary.workflowId &&
                  run.fullSha == commit.fullSha,
            )
            .firstOrNull
            ?.status ??
        BuildStatus.unknown;
  }

  String get label => switch (status) {
    BuildStatus.failure => 'A workflow failed',
    BuildStatus.running => 'Builds in progress',
    BuildStatus.success => 'Builds passed',
    BuildStatus.cancelled => 'Builds cancelled or skipped',
    BuildStatus.unknown =>
      buildError != null ? 'Build status unavailable' : 'No recent builds',
  };
}
