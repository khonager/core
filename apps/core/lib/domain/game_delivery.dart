import 'package:flutter/foundation.dart';

import 'project.dart';

/// External destinations are pinned in the bundled catalog. GitHub metadata
/// confirms a published asset, but never supplies the link we hand to a browser.
class GameDelivery {
  const GameDelivery._(this.label, this.url);
  final String label, url;

  static bool _matchesChannel(String tag, bool dev) {
    // Native snapshots use a distinct prefix, without a SemVer suffix.
    if (RegExp(r'^native-v\d+\.\d+\.\d+$').hasMatch(tag)) return dev;
    return RegExp(
          r'^v\d+\.\d+\.\d+(?:-[A-Za-z0-9]+(?:[.-][A-Za-z0-9]+)*)?$',
        ).hasMatch(tag) &&
        tag.contains('-') == dev;
  }

  static GameDelivery? resolve(
    Project project,
    Iterable<Release> releases,
    TargetPlatform platform,
    bool dev,
  ) {
    final catalog = project.gameDelivery;
    if (catalog == null) return null;
    if (platform == TargetPlatform.iOS) {
      final join = catalog['testFlight'];
      if (join is! String ||
          !RegExp(
            r'^https://testflight\.apple\.com/join/[A-Za-z0-9]{8}$',
          ).hasMatch(join)) {
        return null;
      }
      return GameDelivery._('Open in TestFlight', join);
    }

    final windows = platform == TargetPlatform.windows;
    final android = platform == TargetPlatform.android;
    if (!windows && !android && platform != TargetPlatform.macOS) return null;
    final spec =
        catalog[android
            ? 'androidPreview'
            : windows
            ? 'windowsX64'
            : 'macosUniversal'];
    if (spec is! Map) return null;
    final tag = spec['tag'], name = spec['name'];
    final size = spec['size'], digest = spec['digest'];
    final pin = project.distribution ?? project.linuxX64?['bundled'];
    final projectTag =
        dev == project.distributionDev &&
        pin is Map &&
        pin['tag'] == tag &&
        tag == '${project.id}-${pin['version']}';
    if (!RegExp(
          r'^[A-Za-z0-9][A-Za-z0-9-]*/[\w][\w.-]*$',
        ).hasMatch(project.repository) ||
        tag is! String ||
        (!projectTag && !_matchesChannel(tag, dev)) ||
        name is! String ||
        !RegExp(r'^[\w][\w.-]*$').hasMatch(name) ||
        size is! int ||
        size <= 0 ||
        digest is! String ||
        !RegExp(r'^sha256:[0-9a-f]{64}$').hasMatch(digest)) {
      return null;
    }
    if (android
        ? !dev || !name.endsWith('-Android.apk') || !spec.containsKey('id')
        : windows
        ? !name.endsWith('-Windows-x86_64.zip')
        : !RegExp(r'-macOS-universal\.(zip|dmg)$').hasMatch(name) &&
              !(name.endsWith('-macOS.zip') && spec.containsKey('id'))) {
      return null;
    }

    final matching = releases.where((r) => r.json['tag_name'] == tag).toList();
    if (matching.length != 1 || !project.includesRelease(matching.single)) {
      return null;
    }
    final release = matching.single.json;
    final date = release['published_at'], assets = release['assets'];
    if (release['draft'] != false ||
        release['prerelease'] != dev ||
        (spec.containsKey('sha') &&
            release['target_commitish'] != spec['sha']) ||
        date is! String ||
        DateTime.tryParse(date) == null ||
        release['html_url'] != '${project.githubUrl}/releases/tag/$tag' ||
        assets is! List) {
      return null;
    }
    final matches = assets
        .whereType<Map>()
        .where((a) => a['name'] == name)
        .toList();
    if (matches.length != 1) return null;
    final asset = matches.single;
    final id = asset['id'], pinnedId = spec['id'];
    final url = '${project.githubUrl}/releases/download/$tag/$name';
    if (id is! int ||
        id <= 0 ||
        (spec.containsKey('id') && (pinnedId is! int || pinnedId != id)) ||
        asset['state'] != 'uploaded' ||
        asset['size'] is! int ||
        asset['size'] != size ||
        asset['digest'] != digest ||
        asset['url'] !=
            'https://api.github.com/repos/${project.repository}/releases/assets/$id' ||
        asset['browser_download_url'] != url) {
      return null;
    }
    return GameDelivery._(
      android
          ? 'Android preview'
          : windows
          ? 'Download for Windows x64'
          : 'Download for macOS',
      url,
    );
  }
}
