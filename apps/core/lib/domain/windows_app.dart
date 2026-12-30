import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import '../platform/linux_archive.dart';
import 'project.dart' show compareAvailableVersion;

// Local policy, never decoded from a feed. No arbitrary launcher or URL.
enum WindowsPolicy {
  typesync(
    'typesync',
    'khonager/TypeSync',
    'typesync.exe',
    'TypeSync-VERSION-Windows-x86_64.zip',
  ),
  trans('trans', 'khonager/Trans', 'trans.exe', 'trans-windows-x64-dev.zip'),
  majika(
    'majika',
    'khonager/Majika',
    'majika.exe',
    'Majika-VERSION-Windows-x86_64.zip',
  ),
  unai('unai', 'khonager/UNAI', 'unai.exe', 'UNAI-VERSION-Windows-x86_64.zip'),
  tipstroke(
    'tipstroke',
    'khonager/TipStroke',
    'tipstroke.exe',
    'TipStroke-Windows-x64.zip',
  );

  const WindowsPolicy(this.project, this.repo, this.exe, this.asset);
  final String project, repo, exe, asset;
}

void _check(bool ok) {
  if (!ok) {
    throw const FormatException('Unsupported Windows application release');
  }
}

final _digest = RegExp(r'^sha256:[0-9a-f]{64}$');

class WindowsApp {
  final WindowsPolicy policy;
  final String version, source, digest, indexDigest;
  final int size, id, serial;
  WindowsApp._(
    this.policy,
    this.version,
    this.source,
    this.digest,
    this.indexDigest,
    this.size,
    this.id,
    this.serial,
  );
  bool get development =>
      policy != WindowsPolicy.tipstroke || version != '0.1.3';
  String get tag => switch (policy) {
    WindowsPolicy.typesync => 'v$version-windows.52188744458.1',
    WindowsPolicy.trans =>
      'dev-windows-${version.split('-dev.').last.replaceFirst('-windows.', '-desktop-').replaceFirst('.', '-')}',
    WindowsPolicy.majika => 'v$version',
    WindowsPolicy.tipstroke => development ? 'windows-v$version' : 'v$version',
    WindowsPolicy.unai => 'v${version.replaceFirst('-dev.', '-windows.dev.')}',
  };
  String get asset => policy.asset.replaceFirst('VERSION', version);
  Uri get url =>
      Uri.https('github.com', '/${policy.repo}/releases/download/$tag/$asset');
  // The caller must enforce the fixed catalog HTTPS origin and catalog high-water mark.
  static WindowsApp decode(
    Map<String, dynamic> row,
    WindowsPolicy p, {
    WindowsApp? prior,
  }) {
    const keys = {
      'project',
      'repo',
      'channel',
      'arch',
      'version',
      'source',
      'sha256',
      'inventory',
      'bytes',
      'id',
      'serial',
    };
    _check(
      row.keys.toSet().containsAll(keys) &&
          row.length == keys.length &&
          row['project'] == p.project &&
          row['repo'] == p.repo &&
          row['channel'] == 'development' &&
          row['arch'] == 'windows-x64',
    );
    String text(String k, RegExp r) {
      final s = row[k];
      _check(s is String && r.hasMatch(s));
      return s;
    }

    int number(String k, int cap) {
      final n = row[k];
      _check(n is int && n > 0 && n <= cap);
      return n;
    }

    final v = text(
      'version',
      p == WindowsPolicy.trans
          ? RegExp(
              r'^3\.0\.4-dev\.([1-9]\d{0,8})\.([1-9]\d{0,5})-windows\.([1-9]\d{0,5})$',
            )
          : RegExp(
              r'^(0|[1-9]\d{0,5})\.(0|[1-9]\d{0,5})\.(0|[1-9]\d{0,5})-dev\.([1-9]\d{0,11})$',
            ),
    );
    if (p == WindowsPolicy.typesync) {
      _check(v == '1.1.22-dev.646');
    }
    final a = WindowsApp._(
      p,
      v,
      text('source', RegExp(r'^[a-f0-9]{40}$')),
      text('sha256', _digest),
      text('inventory', _digest),
      number('bytes', 512 * 1024 * 1024),
      number('id', 9007199254740991),
      number('serial', 2147483647),
    );
    if (prior != null) {
      _check(
        a.serial > prior.serial &&
            a.policy == prior.policy &&
            a.id != prior.id &&
            a.digest != prior.digest,
      );
      List<int> parts(String value) => value
          .split(RegExp(r'\.|-dev|-windows'))
          .where((s) => s.isNotEmpty)
          .map(int.parse)
          .toList();
      final old = parts(prior.version), next = parts(v);
      final i = List.generate(
        old.length,
        (i) => i,
      ).firstWhere((i) => old[i] != next[i], orElse: () => -1);
      _check(i >= 0 && next[i] > old[i]);
    }
    return a;
  }

  Map<String, String> inventory(List<int> bytes) {
    _check(
      bytes.isNotEmpty &&
          bytes.length <= 256 * 1024 &&
          'sha256:${sha256.convert(bytes)}' == indexDigest,
    );
    final raw = utf8.decode(bytes);
    final obj = jsonDecode(raw);
    _check(
      obj is Map &&
          obj.length <= 2048 &&
          obj.containsKey(policy.exe) &&
          jsonEncode(obj) == raw,
    );
    final result = <String, String>{}, seen = <String, String>{};
    for (final entry in (obj as Map).entries) {
      final path = entry.key as String;
      if (policy == WindowsPolicy.trans && path == transConfigPath) {
        _check(
          entry.value ==
              'sha256:1d048d7fe748216413044e864b77211def64378a448d0778ed604840cef389ff',
        );
      } else if (policy == WindowsPolicy.majika && jreMarkers.contains(path)) {
        _check(entry.value == 'sha256:${sha256.convert(const <int>[])}');
      } else {
        checkGamePath(path);
      }
      _check(
        path.length <= 220 &&
            entry.value is String &&
            _digest.hasMatch(entry.value),
      );
      var prefix = '';
      for (final part in path.split('/')) {
        _check(
          !part.endsWith('.') &&
              !part.endsWith(' ') &&
              !RegExp(
                r'^(CON|PRN|AUX|NUL|LPT[0-9]|COM[0-9])$',
              ).hasMatch(part.split('.').first.trimRight().toUpperCase()),
        );
        prefix += "/$part";
        _check(seen.putIfAbsent(prefix.toLowerCase(), () => prefix) == prefix);
      }
      result[path] = entry.value;
    }
    return Map.unmodifiable(result);
  }

  Future<void> stage(
    File zip,
    Directory empty,
    List<int> index,
    bool Function() cancelled,
  ) async {
    final files = inventory(index);
    _check(
      FileSystemEntity.typeSync(empty.path, followLinks: false) ==
              FileSystemEntityType.directory &&
          empty.listSync().isEmpty,
    );
    final magic = await zip.openRead(0, 4).expand((c) => c).toList();
    _check(magic.join(',') == '80,75,3,4');
    final hashes = await extractGame(
      archive: zip,
      target: empty,
      files: files.keys.toSet(),
      allowTransConfig: policy == WindowsPolicy.trans,
      allowJreMarkers: policy == WindowsPolicy.majika,
      size: size,
      digest: digest,
      cancelled: cancelled,
    );
    _check(
      !cancelled() &&
          hashes.length == files.length &&
          files.entries.every((f) => hashes[f.key] == f.value),
    );
    await verify(empty, index);
  }

  Future<File> verify(Directory root, List<int> index) async {
    final files = {...inventory(index)};
    Future<void> walk(Directory dir, String prefix) async {
      _check(
        FileSystemEntity.typeSync(dir.path, followLinks: false) ==
            FileSystemEntityType.directory,
      );
      await for (final entry in dir.list(followLinks: false)) {
        final name =
            prefix + entry.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
        if (entry is Directory) {
          _check(files.keys.any((k) => k.startsWith('$name/')));
          await walk(entry, '$name/');
        } else {
          _check(
            entry is File &&
                files.containsKey(name) &&
                files.remove(name) ==
                    'sha256:${await sha256.bind(entry.openRead()).single}',
          );
        }
      }
    }

    await walk(root, '');
    _check(files.isEmpty);
    final exe = File('${root.path}/${policy.exe}');
    final data = await exe.openRead(0, 65536).expand((b) => b).toList();
    _check(data.length >= 64 && data[0] == 77 && data[1] == 90);
    final offset =
        data[60] + 256 * data[61] + 65536 * data[62] + 16777216 * data[63];
    _check(
      offset >= 64 &&
          offset + 6 <= data.length &&
          data.sublist(offset, offset + 6).join(',') == '80,69,0,0,100,134',
    );
    return exe;
  }
}

class WindowsPackage {
  final WindowsApp release;
  final List<int> index;
  WindowsPackage(this.release, List<int> value)
    : index = List.unmodifiable(value) {
    release.inventory(index);
  }
}

class WindowsFeed {
  final int revision;
  final List<WindowsPackage> builds;
  final List<String> _receipts;

  // The publisher promoted the exact 220715342 Windows archive to v0.1.3.
  // Keep the shared feed development-only for older readers. Bind the Stable
  // alias to both approved digests and its own immutable release asset.
  late final List<WindowsPackage> installers = _installers();
  List<WindowsPackage> _installers() {
    final source = builds.where((b) {
      final r = b.release;
      return r.policy == WindowsPolicy.tipstroke &&
          r.version == '0.1.3-dev.220715342' &&
          r.id == 965475307 &&
          r.source == 'a987941cd951b3270317a7ed683def40c7d82ae1' &&
          r.size == 46595710 &&
          r.digest ==
              'sha256:87c2a13b07258914cbf191b6fc703f671b73628a60d5fcbe145902db74898774' &&
          r.indexDigest ==
              'sha256:a8c4c396cbb1baab77842ccf4c5d1cde2252726d81fa80b3cd94617467aa277d';
    }).singleOrNull;
    if (source == null) return builds;
    final r = source.release;
    const asset = 966435386;
    _check(!builds.any((b) => b.release.id == asset));
    final stable = WindowsApp._(
      r.policy,
      '0.1.3',
      '023277d0c3ba4ad140e2f6633ee213d6a3d110e5',
      r.digest,
      r.indexDigest,
      r.size,
      asset,
      r.serial,
    );
    final out = builds.toList();
    final i = out.indexWhere(
      (b) =>
          b.release.policy == r.policy &&
          compareAvailableVersion(stable.version, b.release.version) == 1,
    );
    out.insert(i < 0 ? out.length : i, WindowsPackage(stable, source.index));
    return List.unmodifiable(out);
  }

  WindowsApp? offer(String project, bool development) => installers
      .where(
        (b) =>
            b.release.policy.project == project &&
            b.release.development == development,
      )
      .lastOrNull
      ?.release;
  WindowsFeed._(this.revision, this.builds, this._receipts);
  static WindowsFeed parse(String raw, {WindowsFeed? previous}) {
    _check(utf8.encode(raw).length <= 256 * 1024);
    final doc = jsonDecode(raw);
    _check(
      doc is Map &&
          doc.length == 3 &&
          doc['schema'] == 'core-windows-1' &&
          doc['revision'] is int &&
          doc['releases'] is List,
    );
    final revision = doc['revision'] as int, records = doc['releases'] as List;
    _check(
      revision >= 1 &&
          revision <= 2147483647 &&
          records.isNotEmpty &&
          records.length <= 128,
    );
    final out = <WindowsPackage>[], receipts = <String>[];
    final last = <WindowsPolicy, WindowsApp>{};
    final ids = <int>{};
    for (final row in records) {
      _check(
        row is Map<String, dynamic> &&
            row.length == 2 &&
            row['files'] is Map &&
            row['release'] is Map<String, dynamic>,
      );
      final data = row['release'] as Map<String, dynamic>;
      final policy = WindowsPolicy.values
          .where((p) => p.project == data['project'])
          .firstOrNull;
      _check(policy != null);
      final build = WindowsApp.decode(data, policy!, prior: last[policy]);
      _check(build.id != 966435386 && ids.add(build.id));
      last[policy] = build;
      final fileBytes = utf8.encode(jsonEncode(row['files']));
      out.add(WindowsPackage(build, fileBytes));
      receipts.add(jsonEncode(data));
    }
    if (previous != null) {
      _check(
        revision >= previous.revision &&
            records.length >= previous.builds.length,
      );
      _check(
        revision > previous.revision ||
            records.length == previous.builds.length,
      );
      for (var i = 0; i < previous.builds.length; i++) {
        _check(receipts[i] == previous._receipts[i]);
      }
    }
    return WindowsFeed._(
      revision,
      List.unmodifiable(out),
      List.unmodifiable(receipts),
    );
  }
}
