import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import '../domain/project.dart';
import 'github.dart';

/// The shipped catalog, never downloaded release notes, chooses the entry point.
class LinuxBuild {
  const LinuxBuild({
    required this.version,
    required this.dev,
    required this.digest,
    required this.size,
    this.assetId,
    this.sha,
    this.local,
  });

  final String version, digest;
  final bool dev;
  final int size;
  final int? assetId;
  final String? sha;
  final File? local;

  static LinuxBuild? latest(
    Project project,
    Iterable<Release> releases,
    bool dev,
    Directory offline,
  ) {
    final spec = project.linuxX64;
    if (spec == null || spec['schema'] != 1) return null;
    LinuxBuild? best;
    final pins = [
      if (spec['bundled'] case final Map seed) seed,
      ...(spec['previous'] as List? ?? []).whereType<Map>(),
    ];
    for (final seed in pins) {
      if (dev ||
          seed['name'] is! String ||
          !RegExp(r'^[\w.-]+-Linux-x86_64\.tar\.gz$').hasMatch(seed['name']) ||
          (best != null &&
              (compareAvailableVersion(best.version, seed['version']) ?? 0) <=
                  0)) {
        continue;
      }
      final file = File('${offline.path}/${seed['name']}');
      if (FileSystemEntity.typeSync(file.path, followLinks: false) ==
          FileSystemEntityType.file) {
        best = LinuxBuild(
          version: seed['version'],
          dev: false,
          digest: seed['digest'],
          size: seed['size'],
          local: file,
        );
      }
    }
    for (final release in releases) {
      if (release.dev != dev || release.json['draft'] == true) continue;
      final version = release.version;
      if (version == null ||
          release.tag != 'v$version' ||
          !RegExp(r'^\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?$').hasMatch(version) ||
          (version.contains('-') != dev)) {
        continue;
      }
      if (best != null &&
          (compareAvailableVersion(best.version, version) ?? 0) <= 0) {
        continue;
      }
      final seed = pins.where((s) => s['version'] == version).firstOrNull;
      final name = (spec['asset'] as String).replaceAll('{version}', version);
      final assets = (release.json['assets'] as List? ?? [])
          .whereType<Map>()
          .where(
            (a) =>
                a['name'] == name ||
                (seed != null && a['name'] == seed['name']),
          )
          .toList();
      if (assets.length != 1) continue;
      final asset = assets.single;
      final digest = asset['digest'], size = asset['size'], id = asset['id'];
      if (digest is! String ||
          !RegExp(r'^sha256:[0-9a-f]{64}$').hasMatch(digest) ||
          size is! int ||
          size <= 0 ||
          size > 512 * 1024 * 1024 ||
          id is! int ||
          id <= 0) {
        continue;
      }
      if (seed != null && (digest != seed['digest'] || size != seed['size'])) {
        continue;
      }
      final target = release.json['target_commitish'];
      best = LinuxBuild(
        version: version,
        dev: dev,
        digest: digest,
        size: size,
        assetId: id,
        sha: target is String && RegExp(r'^[a-f0-9]{40}$').hasMatch(target)
            ? target
            : null,
      );
    }
    return best;
  }
}

/// Restartable transfers are keyed by digest. URLs and credentials never go on disk.
class LinuxDownload {
  LinuxDownload(this.github, this.cache);
  final GitHub github;
  final Directory cache;
  final _cancel = Completer<void>();
  bool get cancelled => _cancel.isCompleted;
  void cancel() {
    if (!cancelled) _cancel.complete();
  }

  Future<http.StreamedResponse> _request(
    Uri uri,
    int offset, {
    required bool api,
  }) async {
    final request =
        http.AbortableRequest('GET', uri, abortTrigger: _cancel.future)
          ..followRedirects = false
          ..headers.addAll({
            if (api) ...github.headers,
            'Accept': 'application/octet-stream',
            'Accept-Encoding': 'identity',
            if (offset > 0) 'Range': 'bytes=$offset-',
          });
    return github.client
        .send(request)
        .timeout(
          const Duration(seconds: 30),
          onTimeout: () {
            cancel();
            throw TimeoutException('Download timed out.');
          },
        );
  }

  Future<http.StreamedResponse> _open(
    Project project,
    int id,
    int offset,
  ) async {
    final api = Uri.https(
      'api.github.com',
      '/repos/${project.repository}/releases/assets/$id',
    );
    var response = await _request(api, offset, api: true);
    if (response.statusCode == 302 || response.statusCode == 301) {
      await response.stream.listen(null).cancel();
      final to = Uri.tryParse(response.headers['location'] ?? '');
      if (to == null ||
          to.scheme != 'https' ||
          to.userInfo.isNotEmpty ||
          to.port != 443 ||
          !const {
            'release-assets.githubusercontent.com',
            'objects.githubusercontent.com',
          }.contains(to.host)) {
        throw const FormatException('Unexpected download location.');
      }
      response = await _request(to, offset, api: false);
    }
    return response;
  }

  Future<File> fetch(
    Project project,
    LinuxBuild build,
    void Function(int) progress,
  ) async {
    if (build.local != null) return build.local!;
    await cache.create(recursive: true);
    if (FileSystemEntity.typeSync(cache.path, followLinks: false) !=
        FileSystemEntityType.directory) {
      throw const FileSystemException('Invalid download folder');
    }
    final file = File('${cache.path}/${build.digest.substring(7)}.part');
    final type = FileSystemEntity.typeSync(file.path, followLinks: false);
    if (type != FileSystemEntityType.file &&
        type != FileSystemEntityType.notFound) {
      throw const FileSystemException('Invalid cache file');
    }
    final handle = await file.open(mode: FileMode.append);
    try {
      await handle.lock(FileLock.exclusive);
      var offset = await handle.length();
      if (offset > build.size) {
        await handle.truncate(0);
        offset = 0;
      }
      if (offset < build.size) {
        final response = await _open(project, build.assetId!, offset);
        final partial = response.statusCode == 206;
        if (response.statusCode == 200) {
          await handle.truncate(0);
          offset = 0;
        } else if (!partial ||
            response.headers['content-range'] !=
                'bytes $offset-${build.size - 1}/${build.size}') {
          await response.stream.listen(null).cancel();
          if (response.statusCode == 416 || partial) await handle.truncate(0);
          throw const HttpException('Release download unavailable.');
        }
        progress(offset);
        await for (final chunk in response.stream.timeout(
          const Duration(seconds: 35),
        )) {
          if (cancelled) throw const HttpException('Cancelled.');
          if (offset + chunk.length > build.size) {
            await handle.truncate(0);
            throw const FormatException('Release size mismatch.');
          }
          await handle.writeFrom(chunk);
          offset += chunk.length;
          progress(offset);
        }
        await handle.flush();
      }
      if (offset != build.size) {
        throw const HttpException('Incomplete transfer.');
      }
      if ('sha256:${await sha256.bind(file.openRead()).first}' !=
          build.digest) {
        await handle.truncate(0);
        throw const FormatException('Release checksum mismatch.');
      }
      return file;
    } finally {
      await handle.close();
    }
  }
}
