import 'dart:convert';
import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import '../domain/project.dart';
import '../domain/windows_app.dart';
import '../domain/game_feed.dart';
import 'github.dart';

/// The shipped catalog, never downloaded release notes, chooses the entry point.
class LinuxBuild {
  const LinuxBuild({
    required this.version,
    required this.dev,
    required this.digest,
    required this.size,
    this.preview,
    this.runnerDigest,
    this.deltaDigest,
    this.assetId,
    this.publicDownload,
    this.sha,
    this.local,
  });

  // Only the authenticated release response supplies the private asset ID.
  static LinuxBuild? gram(
    Project p,
    Iterable<Release> releases, {
    required bool windows,
  }) {
    if (p.repository != 'khonager/gram' || p.id != 'gram') return null;
    final candidates = releases
        .where((r) => r.json['tag_name'] == 'native-v0.1.1')
        .toList();
    if (candidates.length != 1) return null;
    final r = candidates.single.json;
    if (r['draft'] != false ||
        r['prerelease'] != true ||
        r['assets'] is! List ||
        r['html_url'] != '${p.githubUrl}/releases/tag/native-v0.1.1') {
      return null;
    }
    final name = windows
        ? 'Gram-0.1.1-Windows-x86_64.zip'
        : 'Gram-0.1.1-Linux-x86_64.tar.gz';
    final assets = (r['assets'] as List)
        .whereType<Map>()
        .where((a) => a['name'] == name)
        .toList();
    if (assets.length != 1) return null;
    final a = assets.single;
    final sha = r['target_commitish'],
        size = a['size'],
        digest = a['digest'],
        id = a['id'];
    if (sha is! String ||
        size is! int ||
        id is! int ||
        digest is! String ||
        a['state'] != 'uploaded' ||
        a['url'] !=
            'https://api.github.com/repos/${p.repository}/releases/assets/$id') {
      return null;
    }
    final key = sha256
        .convert(utf8.encode('0.1.1|$sha|$name|$id|$size|$digest'))
        .toString();
    if (key !=
        (windows
            ? 'bb68742852f9d3b54638e53583b5298927288701a9a287e4e0785d7e8722a979'
            : 'bcce105570c3a3cb0c9855b3c9037054ebe91a5b32557635c68315c8c2741fff')) {
      return null;
    }
    return LinuxBuild(
      version: '0.1.1',
      dev: true,
      assetId: id,
      sha: sha,
      digest: digest,
      size: size,
    );
  }

  factory LinuxBuild.catalog(GameRecord game) {
    final archive = game.archive;
    return LinuxBuild(
      version: game.version,
      dev: true,
      size: archive['size'],
      digest: archive['digest'],
      assetId: archive['id'],
      publicDownload: Uri.parse(archive['browser_download_url']),
      preview: game.release,
      sha: game.release.json['target_commitish'],
      // EOS has its own versioned format. Other titles use core-files-1.
      deltaDigest: game.eos ? null : game.release.deltaDigest,
      runnerDigest: game.runnerDigest,
    );
  }
  final String? runnerDigest;
  final String version, digest;
  final bool dev;
  final int size;
  final Release? preview;
  final String? deltaDigest;
  final int? assetId;
  final Uri? publicDownload;
  final String? sha;
  final File? local;

  // A native release uses a fixed asset name and a versioned tag. Only a
  // catalog pin can enable this format, and only on the Development channel.
  static final _nativeTag = RegExp(
    r'^native-v((?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*))$',
  );
  static final _digest = RegExp(r'^sha256:[0-9a-f]{64}$');
  static final _zipName = RegExp(
    r'^[A-Za-z0-9_][A-Za-z0-9_.-]*-Linux-x86_64\.zip$',
  );
  static final _commit = RegExp(r'^[a-f0-9]{40}$');

  static LinuxBuild? latest(
    Project project,
    Iterable<Release> releases,
    bool dev,
    Directory offline, {
    Directory? downloads,
  }) {
    final spec = project.linuxX64;
    if (spec == null || spec['schema'] != 1) return null;
    // The shared game feed does not support Odd Shift. Keep its Stable
    // distribution and offline seeds separate from this public preview.
    if (dev && project.id == 'odd-shift') {
      final files = spec['files'];
      if (project.repository != 'khonager/core' ||
          spec['private'] != false ||
          spec['asset'] != 'OddShift-{version}-Linux-x86_64.tar.gz' ||
          spec['executable'] != 'OddShift-Linux/OddShift.x86_64' ||
          files is! List ||
          files.singleOrNull != 'OddShift-Linux/OddShift.pck') {
        return null;
      }
      const version = '1.7.0-dev.1';
      return LinuxBuild(
        version: version,
        dev: true,
        assetId: 968985717,
        sha: '78d5753e0523ad93d5e36a8348328c41436e5bd0',
        size: 37727135,
        digest:
            'sha256:f28aad50921a057f76fd0162763bfe0d2d98b788467fc1fba542539fd25b1a3a',
        runnerDigest:
            'sha256:b82e14a8372e07ac58abf333459175bbe2c156e2c66258390dcc7adb4900a535',
        publicDownload: Uri.https(
          'github.com',
          '/khonager/core/releases/download/odd-shift-$version/OddShift-$version-Linux-x86_64.tar.gz',
        ),
      );
    }
    LinuxBuild? best;
    final feed = project.developmentFeed
        ? spec['developmentFeed'] as Map
        : null;
    if (feed != null) {
      if (!dev) return null;
      final String version = feed['version'];
      final name = project.linuxPath(spec['asset'], version);
      for (final folder in [offline, ?downloads]) {
        final file = File('${folder.path}/$name');
        if (FileSystemEntity.typeSync(folder.path, followLinks: false) ==
                FileSystemEntityType.directory &&
            FileSystemEntity.typeSync(file.path, followLinks: false) ==
                FileSystemEntityType.file &&
            file.statSync().size == feed['size']) {
          best = LinuxBuild(
            version: version,
            dev: true,
            digest: feed['digest'],
            size: feed['size'],
            local: file,
          );
          break;
        }
      }
    }
    final specZip = spec['nativeZip'];
    final zip = dev && specZip is Map ? specZip : null;
    final pinnedTag = zip?['tag'], zipName = zip?['name'];
    final floor =
        pinnedTag is String && zipName is String && _zipName.hasMatch(zipName)
        ? _nativeTag.firstMatch(pinnedTag)
        : null;
    final localDigest = zip?['localDigest'],
        zipSize = zip?['localSize'] ?? zip?['size'];
    if (floor != null &&
        localDigest is String &&
        _digest.hasMatch(localDigest) &&
        zipSize is int &&
        zipSize > 0 &&
        zipSize <= 512 * 1024 * 1024) {
      final file = File('${offline.path}/$zipName');
      // The installer hashes this separate local build before extraction.
      // It cannot inherit the GitHub asset's commit or download identity.
      if (FileSystemEntity.typeSync(file.path, followLinks: false) ==
              FileSystemEntityType.file &&
          file.statSync().size == zipSize) {
        best = LinuxBuild(
          version: floor[1]!,
          dev: true,
          digest: localDigest,
          size: zipSize,
          local: file,
        );
      }
    }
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
      var file = File('${offline.path}/${seed['name']}');
      // A known build saved to Downloads is usable without a folder move.
      // Never scan the directory. The installer verifies the full digest
      // and archive before replacing the active build.
      if (downloads != null &&
          identical(seed, spec['bundled']) &&
          !file.existsSync() &&
          FileSystemEntity.typeSync(downloads.path, followLinks: false) ==
              FileSystemEntityType.directory) {
        final saved = File('${downloads.path}/${seed['name']}');
        if (FileSystemEntity.typeSync(saved.path, followLinks: false) ==
                FileSystemEntityType.file &&
            saved.statSync().size == seed['size']) {
          file = saved;
        }
      }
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
      final tag = release.json['tag_name'];
      if (tag is! String) continue;
      final native = _nativeTag.firstMatch(tag);
      final String version, name;
      Map? pin;
      final hosted = spec['distribution'];
      if (feed != null) {
        final label = project.previewVersion(release);
        final target = release.json['target_commitish'];
        if (label == null ||
            label.length > 32 ||
            (compareAvailableVersion(feed['version'], label) ?? -1) < 0 ||
            target is! String ||
            !_commit.hasMatch(target) ||
            target == '0' * 40 ||
            release.json['html_url'] !=
                '${project.githubUrl}/releases/tag/$tag') {
          continue;
        }
        version = label;
        name = project.linuxPath(spec['asset'], version);
      } else if (hosted is Map) {
        final label = hosted['version'];
        if (dev != project.distributionDev ||
            label is! String ||
            !RegExp(r'^\d+\.\d+\.\d+$').hasMatch(label) ||
            tag != '${project.id}-$label' ||
            tag != hosted['tag'] ||
            release.json['prerelease'] != dev ||
            release.json['draft'] != false ||
            release.json['target_commitish'] != hosted['sha'] ||
            release.json['html_url'] !=
                '${project.githubUrl}/releases/tag/$tag') {
          continue;
        }
        version = label.replaceFirst('-', '+');
        name = (spec['asset'] as String).replaceAll('{version}', label);
        if (hosted['name'] != name) continue;
        pin = hosted;
      } else if (dev && spec['nativeTar'] is Map) {
        // Desktop updates can ship without a new personal ZIP. Only the
        // separately pinned hosted tarball can supply a source commit.
        final tar = spec['nativeTar'] as Map;
        if (native == null ||
            tag != tar['tag'] ||
            release.json['draft'] != false ||
            release.json['target_commitish'] != tar['sha'] ||
            release.json['html_url'] !=
                '${project.githubUrl}/releases/tag/$tag') {
          continue;
        }
        version = native[1]!;
        name = (spec['asset'] as String).replaceAll('{version}', version);
        if (name != tar['name']) continue;
        pin = tar;
      } else if (native != null) {
        if (floor == null || zipName is! String) continue;
        version = native[1]!;
        name = zipName;
        if (tag == pinnedTag) {
          pin = zip;
        } else if ((compareAvailableVersion(floor[1]!, version) ?? 0) <= 0) {
          continue;
        }
      } else {
        final seed = spec['bundled'];
        final projectTag =
            !dev &&
            seed is Map &&
            tag == seed['tag'] &&
            tag == '${project.id}-${seed['version']}';
        final label = projectTag ? seed['version'] as String : release.version;
        final template = spec['asset'];
        if (template is! String ||
            label == null ||
            (!projectTag && tag != 'v$label') ||
            !RegExp(r'^\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?$').hasMatch(label) ||
            (label.contains('-') != dev)) {
          continue;
        }
        version = label;
        name = template.replaceAll('{version}', version);
      }
      if (best != null &&
          (compareAvailableVersion(best.version, version) ?? 0) <= 0) {
        continue;
      }
      final seed = native == null && pin == null
          ? pins.where((s) => s['version'] == version).firstOrNull
          : null;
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
          !_digest.hasMatch(digest) ||
          size is! int ||
          size <= 0 ||
          size > 512 * 1024 * 1024 ||
          id is! int ||
          id <= 0) {
        continue;
      }
      if (feed != null && project.previewAsset(release) == null) continue;
      if (seed != null && (digest != seed['digest'] || size != seed['size'])) {
        continue;
      }
      if ((native != null || pin != null) && asset['state'] != 'uploaded') {
        continue;
      }
      final target = pin == null
          ? release.json['target_commitish']
          : pin['sha'];
      if (pin != null &&
          (id != pin['id'] ||
              digest != pin['digest'] ||
              size != pin['size'] ||
              target is! String ||
              !_commit.hasMatch(target))) {
        continue;
      }
      best = LinuxBuild(
        version: version,
        dev: dev,
        digest: digest,
        size: size,
        preview: feed != null || pin?['deltaDigest'] is String ? release : null,
        deltaDigest: pin?['deltaDigest'] is String ? pin!['deltaDigest'] : null,
        assetId: id,
        publicDownload: feed == null
            ? null
            : Uri.parse('${project.githubUrl}/releases/download/$tag/$name'),
        sha: target is String && _commit.hasMatch(target) ? target : null,
      );
    }
    return best;
  }
}

/// Restartable transfers are keyed by digest. URLs and credentials never go on disk.
// Only match a freshly validated offer. No URL, account, path or installer
// command is ever recovered from disk. Never infer consent from a .part.
class TransferIntent {
  TransferIntent(this.cache, this.project, this.build, this.base, this.mode);
  final Directory cache;
  final String project, base, mode;
  final LinuxBuild build;
  File get file =>
      File('${cache.path}/.transfer-${sha256.convert(utf8.encode(project))}');
  String get key => jsonEncode([
    1,
    project,
    base,
    mode,
    build.digest,
    build.size,
    build.version,
    build.dev,
    build.assetId,
    build.sha,
    build.deltaDigest,
  ]);
  bool get matches {
    try {
      return cache.resolveSymbolicLinksSync() == cache.absolute.path &&
          FileSystemEntity.typeSync(file.path, followLinks: false) ==
              FileSystemEntityType.file &&
          file.lengthSync() < 2048 &&
          file.readAsStringSync() == key;
    } on FileSystemException {
      return false;
    }
  }

  void begin() {
    try {
      cache.createSync(recursive: true);
      if (cache.resolveSymbolicLinksSync() != cache.absolute.path) return;
      final temp = cache.createTempSync('.request-');
      try {
        File('${temp.path}/intent')
          ..writeAsStringSync(key, flush: true)
          ..renameSync(file.path);
      } finally {
        temp.deleteSync();
      }
    } on FileSystemException {
      /* A cache without write access cannot resume after exit. */
    }
  }

  void clear() {
    try {
      if (matches) file.deleteSync();
    } on FileSystemException {
      /* read-only cache */
    }
  }
}

class LinuxDownload {
  final WindowsApp? app;
  LinuxDownload(this.github, this.cache, {this.app, this.onWait});
  final void Function(bool)? onWait;
  int _waitSeconds = 0;
  bool waiting = false;
  static final _active = <String>{};
  String? _etag;
  static String? _strong(String? t) =>
      t != null && t.length <= 512 && RegExp(r'^"[!#-~]*"$').hasMatch(t)
      ? t
      : null;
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
    if (cancelled) throw const HttpException('Cancelled.');
    final expiry = Completer<void>();
    final abort = Future.any<void>([_cancel.future, expiry.future]);
    final request = http.AbortableRequest('GET', uri, abortTrigger: abort)
      ..followRedirects = false
      ..headers.addAll({
        if (api) ...github.headers,
        'Accept': 'application/octet-stream',
        'Accept-Encoding': 'identity',
        if (offset > 0 && _etag != null) 'If-Range': _etag!,
        if (offset > 0) 'Range': 'bytes=$offset-',
      });
    return github.client
        .send(request)
        .timeout(
          const Duration(seconds: 30),
          onTimeout: () {
            expiry.complete();
            throw TimeoutException('Download timed out.');
          },
        );
  }

  Future<http.StreamedResponse> _open(
    Project project,
    LinuxBuild build,
    int offset,
  ) async {
    final api = Uri.https(
      'api.github.com',
      '/repos/${project.repository}/releases/assets/${build.assetId!}',
    );
    // Only validated public releases set a canonical download URL.
    // Keep credentials off the web request and the allowlisted CDN redirect.
    final direct = build.publicDownload;
    final verified = app;
    if (verified != null) {
      if (project.repository != verified.policy.repo ||
          project.id != verified.policy.project ||
          direct != verified.url ||
          build.assetId != verified.id ||
          build.size != verified.size ||
          build.sha != verified.source ||
          build.digest != verified.digest ||
          !build.dev ||
          build.version != verified.version) {
        throw const FormatException('Unexpected Windows application');
      }
    } else if (direct != null &&
        (direct.origin != 'https://github.com' ||
            direct.userInfo.isNotEmpty ||
            (!direct.path.startsWith('/khonager/core/releases/download/') &&
                direct.toString() !=
                    'https://github.com/khonager/TipStroke/releases/download/windows-v0.1.3-dev.220572505/TipStroke-Windows-x64.zip'))) {
      throw const FormatException('Unexpected public release URL.');
    }
    var response = await _request(direct ?? api, offset, api: direct == null);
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
    if (onWait == null || build.local != null) {
      return _once(project, build, progress);
    }
    if (!RegExp(r'^sha256:[0-9a-f]{64}$').hasMatch(build.digest)) {
      throw const FormatException('Missing digest');
    }
    final key = '${cache.absolute.path}/${build.digest}';
    if (!_active.add(key)) {
      throw const FileSystemException('Download already active');
    }
    var failures = 0;
    var restarted = false;
    _etag = null;
    try {
      while (!cancelled) {
        try {
          return await _once(project, build, progress);
        } catch (e) {
          if (cancelled) rethrow;
          if (e is HttpException &&
              e.message == 'Invalid resume response.' &&
              !restarted) {
            restarted = true;
            _etag = null;
            progress(0);
            continue;
          }
          if (!(e is TimeoutException ||
              e is SocketException ||
              e is http.ClientException ||
              e is HttpException &&
                  const {
                    'Incomplete transfer.',
                    'Temporary interruption.',
                  }.contains(e.message))) {
            rethrow;
          }
          waiting = true;
          onWait!(true);
          final ms = min(60000, 1000 << min(failures++, 6));
          await _cancel.future.timeout(
            Duration(
              milliseconds:
                  max(_waitSeconds * 1000, ms) + Random().nextInt(ms ~/ 4),
            ),
            onTimeout: () {},
          );
          _waitSeconds = 0;
          waiting = false;
          onWait!(false);
        }
      }
      throw const HttpException('Cancelled.');
    } finally {
      _active.remove(key);
    }
  }

  Future<File> _once(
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
        if (onWait != null) progress(offset);
        final response = await _open(project, build, offset);
        if (onWait != null &&
            const {
              408,
              429,
              500,
              502,
              503,
              504,
            }.contains(response.statusCode)) {
          final until = response.headers['retry-after'];
          var seconds =
              int.tryParse(until ?? '') ??
              (response.statusCode == 429 ? 60 : 0);
          if (until != null && int.tryParse(until) == null) {
            try {
              seconds =
                  HttpDate.parse(until).difference(DateTime.now()).inSeconds +
                  1;
            } catch (_) {
              seconds = 600;
            }
          }
          _waitSeconds = seconds.clamp(0, 86400);
          await response.stream.listen(null).cancel();
          throw const HttpException('Temporary interruption.');
        }
        final tag = _strong(response.headers['etag']);
        final partial = response.statusCode == 206;
        if (response.statusCode == 200) {
          if (response.headers.containsKey('content-range')) {
            await response.stream.listen(null).cancel();
            throw const FormatException('Invalid range.');
          }
          await handle.truncate(0);
          offset = 0;
        } else if (!partial ||
            (_etag != null && offset > 0 && tag != _etag) ||
            response.headers['content-range'] !=
                'bytes $offset-${build.size - 1}/${build.size}') {
          await response.stream.listen(null).cancel();
          if (response.statusCode == 416 || partial) {
            await handle.truncate(0);
            if (offset > 0 && onWait != null) {
              throw const HttpException('Invalid resume response.');
            }
          }
          throw const HttpException('Release download unavailable.');
        }
        if (onWait != null) _etag = tag;
        if ((response.contentLength != null &&
                response.contentLength! > build.size - offset) ||
            (response.headers['content-encoding'] ?? 'identity') !=
                'identity') {
          await response.stream.listen(null).cancel();
          throw const FormatException('Invalid response size or encoding.');
        }
        // Truncating a partial file does not rewind its open handle.
        await handle.setPosition(offset);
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
      // Windows byte-range locks also block a second handle in this
      // process. Hash through the locked descriptor, including resumed bytes.
      Stream<List<int>> readLocked() async* {
        await handle.setPosition(0);
        var remaining = build.size;
        while (remaining > 0) {
          if (cancelled) throw const HttpException('Cancelled.');
          final block = await handle.read(remaining.clamp(1, 128 * 1024));
          if (block.isEmpty) throw const HttpException('Incomplete transfer.');
          remaining -= block.length;
          yield block;
        }
      }

      if ('sha256:${await sha256.bind(readLocked()).single}' != build.digest ||
          await handle.length() != build.size) {
        await handle.truncate(0);
        throw const FormatException('Release checksum mismatch.');
      }
      return file;
    } finally {
      await handle.close();
    }
  }
}
