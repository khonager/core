import '../domain/project.dart';
import 'github.dart';
import 'linux_download.dart';

const Project coreReleaseProject = Project(
  id: 'core',
  name: 'Core',
  description: '',
  repository: 'khonager/core',
);

final _repo = '/repos/${coreReleaseProject.repository}';
final _tag = RegExp(
  r'^core-linux-v((?:0|[1-9]\d*)\.(?:0|[1-9]\d*)\.(?:0|[1-9]\d*)-dev\.[1-9]\d*)$',
);
final _sha = RegExp(r'^[0-9a-f]{40}$');
final _digest = RegExp(r'^sha256:[0-9a-f]{64}$');

bool _validSha(Object? value) =>
    value is String && _sha.hasMatch(value) && value != '0' * 40;

LinuxBuild? _build(Map release) {
  final tag = release['tag_name'], published = release['published_at'];
  final sha = release['target_commitish'], assets = release['assets'];
  final web = '${coreReleaseProject.githubUrl}/releases';
  final version = tag is String ? _tag.firstMatch(tag)?.group(1) : null;
  if (version == null ||
      release['draft'] != false ||
      release['prerelease'] != true ||
      published is! String ||
      DateTime.tryParse(published) == null ||
      !_validSha(sha) ||
      release['html_url'] != '$web/tag/$tag' ||
      assets is! List) {
    return null;
  }

  final name = 'Core-$version-Linux-x86_64.tar.gz';
  final matching = assets
      .whereType<Map>()
      .where((a) => a['name'] == name)
      .toList();
  if (matching.length != 1) return null;
  final asset = matching.single;
  final id = asset['id'], digest = asset['digest'], size = asset['size'];
  if (asset['state'] != 'uploaded' ||
      id is! int ||
      id <= 0 ||
      size is! int ||
      size <= 0 ||
      size > 128 * 1024 * 1024 ||
      digest is! String ||
      !_digest.hasMatch(digest) ||
      asset['url'] != 'https://api.github.com$_repo/releases/assets/$id' ||
      asset['browser_download_url'] != '$web/download/$tag/$name') {
    return null;
  }
  return LinuxBuild(
    version: version,
    dev: true,
    sha: sha as String,
    assetId: id,
    publicDownload: Uri.parse('$web/download/$tag/$name'),
    digest: digest,
    size: size,
  );
}

/// Linux Core updates come exclusively from the Core repository. A newer
/// version number alone cannot authorize a change of Git history.
Future<LinuxBuild?> checkCoreRelease(GitHub github, String currentSha) async {
  if (!_validSha(currentSha)) return null;
  LinuxBuild? latest;
  const pageSize = 100;
  for (var page = 1; ; page++) {
    final releases = await github.get(
      '$_repo/releases',
      query: {'per_page': '$pageSize', 'page': '$page'},
      revalidate: true,
    );
    if (releases is! List) return null;
    for (final release in releases.whereType<Map>()) {
      final build = _build(release);
      if (build == null) continue;
      if (latest == null ||
          (compareAvailableVersion(latest.version, build.version) ?? 0) > 0) {
        latest = build;
      } else if (latest.version == build.version &&
          (latest.sha != build.sha ||
              latest.assetId != build.assetId ||
              latest.digest != build.digest ||
              latest.size != build.size)) {
        return null;
      }
    }
    if (releases.length < pageSize) break;
  }

  if (latest == null || latest.sha == currentSha) return null;
  try {
    final comparison = await github.get(
      '$_repo/compare/$currentSha...${latest.sha}',
      revalidate: true,
    );
    if (comparison is! Map || comparison['status'] != 'ahead') return null;
    for (final key in ['base_commit', 'merge_base_commit']) {
      if (comparison.containsKey(key)) {
        final base = comparison[key];
        if (base is! Map || base['sha'] != currentSha) return null;
      }
    }
    return latest;
  } on GitHubException catch (e) {
    // GitHub cannot establish ancestry for a local or missing commit.
    if (e.statusCode == 404 || e.statusCode == 422) return null;
    rethrow;
  }
}
