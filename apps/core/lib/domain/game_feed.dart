import 'dart:convert';

import 'project.dart';

const _repository = 'khonager/core';
const _web = 'https://github.com/$_repository';
const gameFeedLimit = 256 * 1024;

void _check(bool valid) {
  if (!valid) throw const FormatException('Invalid public game catalog.');
}

void _fields(Map row, Set<String> names) =>
    _check(row.length == names.length && row.keys.every(names.contains));

bool _positive(Object? x, int max) => x is int && x > 0 && x <= max;

final _version = RegExp(
  r'^(0|[1-9]\d{0,5})\.(0|[1-9]\d{0,5})\.(0|[1-9]\d{0,5})$',
);
final _digest = RegExp(r'^sha256:[a-f0-9]{64}$');
final _commit = RegExp(r'^[a-f0-9]{40}$');
final _newGame = RegExp(r'^game-[a-z0-9][a-z0-9-]{0,36}$');
final _title = RegExp(r'^[A-Za-z0-9][A-Za-z0-9 ._-]{0,47}$');

/// Only public Linux Development builds. No paths, repositories, command
/// lines, auth choices or URLs come from the network.
class GameRecord {
  GameRecord._(this.id, this.title, this.version, this.archive, this.release);
  final String id, version;
  final String? title;
  final Map<String, dynamic> archive;
  final Release release;
  bool get eos => id == 'elemental';

  String get runnerDigest => eos
      ? 'sha256:282e94c68452b889e85f8ce42bc08ddc3bab8fce0633c567ddd4856c02e1942a'
      : 'sha256:b82e14a8372e07ac58abf333459175bbe2c156e2c66258390dcc7adb4900a535';

  Project get newProject => Project(
    id: id,
    name: title!,
    category: 'Games',
    description: 'Public Linux Development preview.',
    repository: _repository,
    linuxX64: {
      'schema': 1,
      'private': false,
      'catalogDevelopment': true,
      'asset': '$id-{version}-Linux-x86_64.tar.gz',
      'executable': '$id-Linux/$id.x86_64',
      'files': ['$id-Linux/$id.pck'],
    },
  );

  bool supports(Project project) {
    if (project.id != id) return false;
    if (id == 'gram') {
      return project.repository == 'khonager/gram' &&
          project.linuxX64?['catalogDevelopment'] == true &&
          project.linuxX64?['executable'] == 'Gram-Linux/Gram.x86_64';
    }
    if (id == 'glowferry') {
      return project.repository == _repository &&
          project.linuxX64?['catalogDevelopment'] == true &&
          project.linuxX64?['executable'] == 'Glowferry-Linux/Glowferry.x86_64';
    }
    if (eos) return project.developmentFeed;
    if (id == 'shadow-strike-arena') {
      final pin = project.linuxX64?['publicRevision'];
      return project.repository == 'khonager/ShadowStrikeArena' &&
          pin is Map &&
          (compareAvailableVersion(pin['version'], version) == 1 ||
              (pin['version'] == version &&
                  pin['digest'] == archive['digest']));
    }
    return project.repository == _repository &&
        project.linuxX64?['catalogDevelopment'] == true &&
        project.name == title;
  }

  factory GameRecord.parse(Map row, Set<int> ids, {bool gram = false}) {
    final id = row['id'] as String, version = row['version'] as String;
    final tag = row['tag'] as String, sha = row['sha'] as String;
    final eos = id == 'elemental', shadow = id == 'shadow-strike-arena';
    _check(gram == (id == 'gram'));
    final extra = !gram && !eos && !shadow && id != 'glowferry';
    _fields(row, {'id', 'version', 'tag', 'sha', 'assets', if (extra) 'title'});
    if (extra) {
      _check(
        _newGame.hasMatch(id) &&
            _title.hasMatch(row['title']) &&
            row['title'].trim() == row['title'],
      );
    }
    _check(
      _version.hasMatch(version) &&
          version != '0.0.0' &&
          tag == (eos ? '$id-$version-dev.1' : '$id-$version') &&
          _commit.hasMatch(sha) &&
          sha != '0' * 40,
    );
    final label = version.endsWith('.0')
        ? version.substring(0, version.length - 2)
        : version;
    final stem = 'Elemental-Crossing-v$label';
    final prefix = gram
        ? 'Gram'
        : shadow
        ? 'ShadowStrikeArena'
        : id == 'glowferry'
        ? 'Glowferry'
        : id;
    final archive = eos
        ? '$stem-Linux.tar.gz'
        : '$prefix-$version-Linux-x86_64.tar.gz';
    final manifest = eos ? '$stem.delta.json' : '$id.delta.json';
    final files = row['assets'] as List;
    _check(files.isNotEmpty && files.length <= (gram ? 1 : 66));
    final assets = <String, Map<String, dynamic>>{};
    final patch = eos
        ? RegExp(
            r'^Elemental-Crossing-v\d{1,6}\.\d{1,6}(?:\.\d{1,6})?-to-v' +
                RegExp.escape(label) +
                r'\.coredelta$',
          )
        : RegExp(
            '^${RegExp.escape(id)}'
            r'-(?:[0-9]|[1-5][0-9]|6[0-3])\.coredelta$',
          );
    final patchLimit = (eos ? 64 : 32) << 20;
    var patchBytes = 0;
    for (final a in files.cast<Map<String, dynamic>>()) {
      _fields(a, {'name', 'id', 'digest', 'size'});
      final name = a['name'] as String;
      final alternative =
          eos &&
          name.endsWith('.delta.json') &&
          patch.hasMatch(name.replaceFirst('.delta.json', '.coredelta'));
      final limit = name == archive
          ? 512 << 20
          : name == manifest || alternative
          ? 65536
          : eos && name == '$stem-LAB.md'
          ? 1 << 20
          : eos &&
                (name == '$stem-Asset-Credits.txt' ||
                    name == '$stem-Audio-Credits.txt')
          ? 256 << 10
          : patch.hasMatch(name)
          ? patchLimit
          : 0;
      _check(
        !assets.containsKey(name) &&
            _positive(a['size'], limit) &&
            _positive(a['id'], 9007199254740991) &&
            ids.add(a['id']) &&
            _digest.hasMatch(a['digest']) &&
            a['digest'] != 'sha256:${'0' * 64}',
      );
      if (patch.hasMatch(name)) patchBytes += a['size'] as int;
      assets[name] = {
        for (final field in ['name', 'id', 'size', 'digest']) field: a[field],
        'state': 'uploaded',
        'url':
            'https://api.github.com/repos/$_repository/releases/assets/${a["id"]}',
        'browser_download_url': '$_web/releases/download/$tag/$name',
      };
    }
    _check(
      assets.containsKey(archive) &&
          patchBytes <= patchLimit &&
          (files.length == 1 ||
              (assets.containsKey(manifest) &&
                  patchBytes > 0 &&
                  (!eos || assets.containsKey('$stem-LAB.md')))),
    );
    final release = Release({
      'tag_name': tag,
      'target_commitish': sha,
      'draft': false,
      'prerelease': true,
      'html_url': '$_web/releases/tag/$tag',
      'assets': [
        for (final name in assets.keys.toList()..sort()) assets[name]!,
      ],
    }, deltaDigest: assets[manifest]?['digest']);
    return GameRecord._(id, row['title'], version, assets[archive]!, release);
  }
}

/// Immutable history keeps installed versions verifiable while offline.
class WindowsRecord {
  final Map<String, dynamic> row;
  WindowsRecord._(this.row);
  String get game => row['game'];
  String get version => row['version'];
  String get pack => row['pack'];
  String get digest => row['digest'];
  int get size => row['size'];
  int get id => row['id'];
  Uri get url =>
      Uri.parse('$_web/releases/download/${row["tag"]}/${row["name"]}');
  factory WindowsRecord.parse(
    Map<String, dynamic> row,
    Set<int> ids,
    GameRecord current,
  ) {
    _fields(row, {
      'game',
      'version',
      'tag',
      'name',
      'id',
      'size',
      'digest',
      'pack',
    });
    final v = row['version'] as String;
    final short = v.endsWith('.0') ? v.substring(0, v.length - 2) : v;
    final eos = current.eos, glow = current.id == 'glowferry';
    final gram = current.id == 'gram';
    final name = eos
        ? 'Elemental-Crossing-v$short-Windows.zip'
        : '${gram
              ? 'Gram'
              : glow
              ? 'Glowferry'
              : 'ShadowStrikeArena'}-$v-Windows-x86_64.zip';
    final tag = eos ? 'elemental-$v-dev.1' : '${current.id}-$v';
    final base = gram
        ? '0.1.1'
        : eos
        ? '0.31.0'
        : glow
        ? '0.1.0'
        : '0.5.2';
    _check(
      (eos || glow || gram || current.id == 'shadow-strike-arena') &&
          _version.hasMatch(v) &&
          compareAvailableVersion(base, v) == 1 &&
          [0, 1].contains(compareAvailableVersion(v, current.version)) &&
          row['tag'] == tag &&
          row['name'] == name &&
          _positive(row['id'], 9007199254740991) &&
          ids.add(row['id']) &&
          _positive(row['size'], 512 << 20) &&
          [
            row['digest'],
            row['pack'],
          ].every((x) => _digest.hasMatch(x) && x != 'sha256:${'0' * 64}'),
    );
    return WindowsRecord._(Map.unmodifiable(row));
  }
}

class GameFeed {
  GameFeed._(this.revision, this.entries, this.windows);
  final List<WindowsRecord> windows;

  // Windows preview 18 requires two mobile guides absent from this exact ZIP.
  // Keep this qualification local to clients that support the new inventory.
  // It must not change the append-only rows used to validate older feeds.
  static final _shadow57 = WindowsRecord._(const {
    'game': 'shadow-strike-arena',
    'version': '0.5.7',
    'tag': 'shadow-strike-arena-0.5.7',
    'name': 'ShadowStrikeArena-0.5.7-Windows-x86_64.zip',
    'id': 968161069,
    'size': 43613067,
    'digest':
        'sha256:d41b043de26a2275475aee922a877f55a6e05f69d3a095d536b668d7322a5e58',
    'pack':
        'sha256:7557b4c3f54611d1d30a7e4b2e0ab0ca4d4ccc64461b8617c8d65278a0fa6934',
  });
  // Only the Windows installer containing these explicit file policies can
  // offer this runtime. Do not change the shared feed or its rollback checks.
  // Retain the last flat package for offline upgrades and rollback.
  static final shadowWindows = List<WindowsRecord>.unmodifiable([
    WindowsRecord._(const {
      'game': 'shadow-strike-arena',
      'version': '0.5.10',
      'tag': 'shadow-strike-arena-0.5.10',
      'name': 'ShadowStrikeArena-0.5.10-Windows-x86_64.zip',
      'id': 969408128,
      'digest':
          'sha256:a5948aef0dc7a493e59323633d64915fde8f335d19a6959650c4b85c5af52eae',
      'size': 43627285,
      'pack':
          'sha256:864935d2a63f1bde3a86d4e3ce81bf997e63f27b7053906701963cf19b5660d5',
    }),
    WindowsRecord._(const {
      'game': 'shadow-strike-arena',
      'version': '0.6.0',
      'tag': 'shadow-strike-arena-0.6.0',
      'name': 'ShadowStrikeArena-0.6.0-Windows-x86_64.zip',
      'id': 969587229,
      'size': 47530536,
      'digest':
          'sha256:3345635bd243645cdc1925b7613a40d62a604e17fa2d606477b34fe2f1b0c63a',
      'pack':
          'sha256:b53fee2ac8c986679ac2debeb9415b9d343d2bb26fffde4df2784c0329851c42',
    }),
    WindowsRecord._(const {
      'game': 'shadow-strike-arena',
      'version': '0.6.1',
      'tag': 'shadow-strike-arena-0.6.1',
      'name': 'ShadowStrikeArena-0.6.1-Windows-x86_64.zip',
      'id': 971833626,
      'size': 49525985,
      'digest':
          'sha256:82b673e3719459fa250a31c0bd0b5dbd57e3f78851f236502766dc8621288411',
      'pack':
          'sha256:6aa577e86ae0a635a3c84659082fbf8c307120347858a44cd9759db637d3899f',
    }),
    WindowsRecord._(const {
      'game': 'shadow-strike-arena',
      'version': '0.6.2',
      'tag': 'shadow-strike-arena-0.6.2',
      'name': 'ShadowStrikeArena-0.6.2-Windows-x86_64.zip',
      'id': 981727336,
      'size': 49524182,
      'digest':
          'sha256:db21c6178f5525702f1d6eb180d8d4f5b2ae443edb0a7c7421aa26fa8f89909f',
      'pack':
          'sha256:adf709745331b6bc3dc8687be772892e0f021443d35c387fbf9190cd27502bad',
    }),
    WindowsRecord._(const {
      'game': 'shadow-strike-arena',
      'version': '0.6.3',
      'tag': 'shadow-strike-arena-0.6.3',
      'name': 'ShadowStrikeArena-0.6.3-Windows-x86_64.zip',
      'id': 984162392,
      'size': 52270052,
      'digest':
          'sha256:8e4068b47a5f26321a57114034b7bd5e6de4c314086dd8280a4043aacf549c02',
      'pack':
          'sha256:ce93e61d87f0ec987b6d354531d80ae16cdf788ad8328d6f545ad4e5e624345f',
    }),
    WindowsRecord._(const {
      'game': 'shadow-strike-arena',
      'version': '0.6.4',
      'tag': 'shadow-strike-arena-0.6.4',
      'name': 'ShadowStrikeArena-0.6.4-Windows-x86_64.zip',
      'id': 984479267,
      'size': 52291170,
      'digest':
          'sha256:7f88fad6278afe471eac5f814fce4abf929e658c0fdf6692bcaf8f0f9109456a',
      'pack':
          'sha256:fcd1bf19731c0824f3847ec300adc36d0c9fa966ed7f83dc4439eaa121047a4b',
    }),
    WindowsRecord._(const {
      'game': 'shadow-strike-arena',
      'version': '0.6.5',
      'tag': 'shadow-strike-arena-0.6.5',
      'name': 'ShadowStrikeArena-0.6.5-Windows-x86_64.zip',
      'id': 984680382,
      'size': 52303143,
      'digest':
          'sha256:b64abb7e64b472905b93d7baa761097f491d37fc9663456a40cb85b2ed636960',
      'pack':
          'sha256:efe9a85595d33103e639b539ff0b1f8193584b04c03457a8cf02042f6732102a',
    }),
    WindowsRecord._(const {
      'game': 'shadow-strike-arena',
      'version': '0.6.6',
      'tag': 'shadow-strike-arena-0.6.6',
      'name': 'ShadowStrikeArena-0.6.6-Windows-x86_64.zip',
      'id': 984765244,
      'size': 52326001,
      'digest':
          'sha256:84ef1cde391efebc0a72d0abce3752704cb08293c12b97764fd4971fa60bbf68',
      'pack':
          'sha256:10aa8e0b1a0d056ff575519b3051fd4768854f1a93b0d8c3b483332d1f1cac40',
    }),
    WindowsRecord._(const {
      'game': 'shadow-strike-arena',
      'version': '0.6.7',
      'tag': 'shadow-strike-arena-0.6.7',
      'name': 'ShadowStrikeArena-0.6.7-Windows-x86_64.zip',
      'id': 984856812,
      'size': 52337171,
      'digest':
          'sha256:4f557b9087b53668e7d36e232c10114235282b11d219251cd9c7c9bbf1682bb9',
      'pack':
          'sha256:ec8f8e5476e44d22f6528d22d0b826fc7d44b3a99fb26d90a9c3f0db014a3c53',
    }),
    WindowsRecord._(const {
      'game': 'shadow-strike-arena',
      'version': '0.6.8',
      'tag': 'shadow-strike-arena-0.6.8',
      'name': 'ShadowStrikeArena-0.6.8-Windows-x86_64.zip',
      'id': 984943372,
      'size': 52343992,
      'digest':
          'sha256:3fd26bc11dddfae1684589ee090506a21b5a7e3c4faed4bab49cb8f55f345f6d',
      'pack':
          'sha256:26944f99a2a39cb5d5792180ab0fa1988f2435940200ab6ff40079ce48458cd5',
    }),
    WindowsRecord._(const {
      'game': 'shadow-strike-arena',
      'version': '0.6.9',
      'tag': 'shadow-strike-arena-0.6.9',
      'name': 'ShadowStrikeArena-0.6.9-Windows-x86_64.zip',
      'id': 985174633,
      'size': 52349374,
      'digest':
          'sha256:0dbeb15b97b401bb416f9f7876aab53810ee3c99fabee03e9a66316bb87c8781',
      'pack':
          'sha256:29f90b7a7b7c15982666b59eb8812cbc6fd8af2843a3b0beef850778ebed2f3c',
    }),
    WindowsRecord._(const {
      'game': 'shadow-strike-arena',
      'version': '0.6.10',
      'tag': 'shadow-strike-arena-0.6.10',
      'name': 'ShadowStrikeArena-0.6.10-Windows-x86_64.zip',
      'id': 985572304,
      'size': 52349909,
      'digest':
          'sha256:700c4b2e85d06790f297645d7630d2794d5dd05f0ccd98914ad0b284913a396b',
      'pack':
          'sha256:dc92849ad6b5c34022c2fd59c6b75148678e32c2d57c8cd9abaabb96317c1f72',
    }),
    WindowsRecord._(const {
      'game': 'shadow-strike-arena',
      'version': '0.6.11',
      'tag': 'shadow-strike-arena-0.6.11',
      'name': 'ShadowStrikeArena-0.6.11-Windows-x86_64.zip',
      'id': 985876208,
      'size': 52478597,
      'digest':
          'sha256:88847af3ee4ed0a9438c4b765ee17513b93ee30a3f857cdc42a78acf4949c7d2',
      'pack':
          'sha256:abc5efd60eb21d7f7ea81c2dd178690c8d8e5468af88f0dd6fd0a85e4b222f5f',
    }),
    WindowsRecord._(const {
      'game': 'shadow-strike-arena',
      'version': '0.6.12',
      'tag': 'shadow-strike-arena-0.6.12',
      'name': 'ShadowStrikeArena-0.6.12-Windows-x86_64.zip',
      'id': 986378491,
      'size': 52512797,
      'digest':
          'sha256:57736f75887e284bebaa1626f36b4a6a6933963b0e3f772bee92f7fe827e0674',
      'pack':
          'sha256:e07b5929042789f04176afc6af83bf79168b6ac7c3aa3a845051b23d59429aa2',
    }),
    WindowsRecord._(const {
      'game': 'shadow-strike-arena',
      'version': '0.6.13',
      'tag': 'shadow-strike-arena-0.6.13',
      'name': 'ShadowStrikeArena-0.6.13-Windows-x86_64.zip',
      'id': 986455952,
      'size': 52520876,
      'digest':
          'sha256:4df51fd86e498422cd252c70e18d997bf31cdb9e9aa7fa12bd1c53d552b81909',
      'pack':
          'sha256:9b1d422ea03fe6cb744c5afc7874fa32cfd025c457305c03cf7aa87e9652d0a9',
    }),
    WindowsRecord._(const {
      'game': 'shadow-strike-arena',
      'version': '0.6.14',
      'tag': 'shadow-strike-arena-0.6.14',
      'name': 'ShadowStrikeArena-0.6.14-Windows-x86_64.zip',
      'id': 986756197,
      'size': 52529447,
      'digest':
          'sha256:78f66fffede9f5c24d8d204eefa235d3f3f76332dacaf4d48ec523fdbcfc98f6',
      'pack':
          'sha256:2055061d7a478cf530ffac1c48ca46d62ec6c50ed29fbef8d06cde6010d00978',
    }),
    WindowsRecord._(const {
      'game': 'shadow-strike-arena',
      'version': '0.6.15',
      'tag': 'shadow-strike-arena-0.6.15',
      'name': 'ShadowStrikeArena-0.6.15-Windows-x86_64.zip',
      'id': 986828495,
      'size': 52598454,
      'digest':
          'sha256:74c8562aa0425b082a450dc07cfd292946bbfc323b8553001b4dd3c845c5e66e',
      'pack':
          'sha256:d69f552f328e3099e73a3561b050c4216e9aa8284c512bcf2bb004a8dd608a60',
    }),
    WindowsRecord._(const {
      'game': 'shadow-strike-arena',
      'version': '0.6.16',
      'tag': 'shadow-strike-arena-0.6.16',
      'name': 'ShadowStrikeArena-0.6.16-Windows-x86_64.zip',
      'id': 986901303,
      'size': 52599215,
      'digest':
          'sha256:94bd1282b8edfe56739d1a8fbf387ac9e272d2288bd5a1e476b1cefa4fa6ef1b',
      'pack':
          'sha256:bcf2708bdede3b269bbd1e63731c3d396ca514e44a82c4c596d765be7ee0645b',
    }),
    WindowsRecord._(const {
      'game': 'shadow-strike-arena',
      'version': '0.6.17',
      'tag': 'shadow-strike-arena-0.6.17',
      'name': 'ShadowStrikeArena-0.6.17-Windows-x86_64.zip',
      'id': 986956531,
      'size': 52609701,
      'digest':
          'sha256:23a3ec178d78bbafb7f1d1ff8da7176f9355450fac319386b8140d07c1128349',
      'pack':
          'sha256:caa069aca308ee7bf1d6ca16c676ecf8fe668b8e830b624ab95b6dcc26bd76c3',
    }),
    WindowsRecord._(const {
      'game': 'shadow-strike-arena',
      'version': '0.6.18',
      'tag': 'shadow-strike-arena-0.6.18',
      'name': 'ShadowStrikeArena-0.6.18-Windows-x86_64.zip',
      'id': 987030444,
      'size': 52615187,
      'digest':
          'sha256:11169c87cbda4573db05f75d7aa8d9da487c9ad97189a96259e80e3a7144a2ec',
      'pack':
          'sha256:30965bac6151b7b02686e1bef62f6f84106c2f3f0c3d2013364ad4d896c21630',
    }),
    WindowsRecord._(const {
      'game': 'shadow-strike-arena',
      'version': '0.6.19',
      'tag': 'shadow-strike-arena-0.6.19',
      'name': 'ShadowStrikeArena-0.6.19-Windows-x86_64.zip',
      'id': 987089700,
      'size': 52617773,
      'digest':
          'sha256:dae5b5c27cf38fc5afce4c5d306475931e9142c9560a7578b812fb62f1635a3e',
      'pack':
          'sha256:0778d5a8f075f366865fa17743b368ce3b96f8df101c35dddcd2dc73825a7c69',
    }),
    WindowsRecord._(const {
      'game': 'shadow-strike-arena',
      'version': '0.6.22',
      'tag': 'shadow-strike-arena-0.6.22',
      'name': 'ShadowStrikeArena-0.6.22-Windows-x86_64.zip',
      'id': 987262201,
      'size': 52642275,
      'digest':
          'sha256:b0a65aec6feb0c5bf877a8358e0d98fe4458d7e278b9d37e579388c5d8338eaf',
      'pack':
          'sha256:3aac93de694ea3f93673bdd801c425d2ea0f5d3d7f286013f24042c75bd9da4d',
    }),
    WindowsRecord._(const {
      'game': 'shadow-strike-arena',
      'version': '0.6.23',
      'tag': 'shadow-strike-arena-0.6.23',
      'name': 'ShadowStrikeArena-0.6.23-Windows-x86_64.zip',
      'id': 987340077,
      'size': 52656417,
      'digest':
          'sha256:85bcd67db8b2f00491e627ce0f296c2b06c950ec0f091ff8358971439e84e85d',
      'pack':
          'sha256:f5ecd27f24c2c8c602c19c9e90f2ea8788703eee97425b753248ed806b5d9e82',
    }),
    WindowsRecord._(const {
      'game': 'shadow-strike-arena',
      'version': '0.6.25',
      'tag': 'shadow-strike-arena-0.6.25',
      'name': 'ShadowStrikeArena-0.6.25-Windows-x86_64.zip',
      'id': 987471760,
      'size': 52762045,
      'digest':
          'sha256:d12837df98f4db2c55a3cff654082771cf5e26a7f5af0f974e0e6f83502bca6b',
      'pack':
          'sha256:d37045094a6974c819816b17b42f321d1d11b652931d669b0941485ad5bbaab1',
    }),
    WindowsRecord._(const {
      'game': 'shadow-strike-arena',
      'version': '0.6.26',
      'tag': 'shadow-strike-arena-0.6.26',
      'name': 'ShadowStrikeArena-0.6.26-Windows-x86_64.zip',
      'id': 987524082,
      'size': 52855719,
      'digest':
          'sha256:31d33326c2b9504c62a83e99806e6cef7822014f13e50b87fd89ea9ffe1cb062',
      'pack':
          'sha256:81719c5b085a5c8c2ccbe34f238a911e8a87d953a873e5f75c36dbc8a4bec732',
    }),
  ]);
  late final List<WindowsRecord> windowsInstallers = _installers();
  List<WindowsRecord> _installers() {
    final pin = _shadow57;
    if (!entries.containsKey(pin.game)) return windows;
    // Never let a shared-feed row replace the reviewed archive or authorize
    // additional native libraries. New plugin layouts require a client review.
    final rows = windows
        .where(
          (w) =>
              w.game != pin.game ||
              compareAvailableVersion(w.version, shadowWindows.first.version) ==
                  1,
        )
        .toList();
    if (!rows.any((w) => w.game == pin.game && w.version == pin.version)) {
      final next = rows.indexWhere(
        (w) =>
            w.game == pin.game &&
            compareAvailableVersion(pin.version, w.version) == 1,
      );
      rows.insert(next < 0 ? rows.length : next, pin);
    }
    return List.unmodifiable([...rows, ...shadowWindows]);
  }

  final int revision;
  final Map<String, GameRecord> entries;

  factory GameFeed.parse(
    String text, {
    GameFeed? previous,
    bool extra = false,
    bool gram = false,
  }) {
    _check(utf8.encode(text).length <= gameFeedLimit);
    final data = jsonDecode(text) as Map;
    _fields(data, {
      'schema',
      'channel',
      'revision',
      'games',
      if (data.containsKey('windows')) 'windows',
    });
    final games = data['games'] as List;
    _check(
      data['schema'] is int &&
          data['schema'] == 1 &&
          data['channel'] == 'development' &&
          // Revision zero is reserved for an offline bootstrap.
          ((previous == null &&
                  data['revision'] is int &&
                  data['revision'] == 0) ||
              _positive(data['revision'], 2147483647)) &&
          games.isNotEmpty &&
          games.length <= 32,
    );
    final entries = <String, GameRecord>{};
    final ids = <int>{};
    for (final game in games) {
      final record = GameRecord.parse(game, ids, gram: gram);
      _check(!entries.containsKey(record.id));
      entries[record.id] = record;
    }
    _check(
      gram
          ? !extra && entries.length == 1 && entries.containsKey('gram')
          : extra
          ? entries.length == 1 && entries.containsKey('glowferry')
          : !entries.containsKey('glowferry') &&
                entries.containsKey('elemental') &&
                entries.containsKey('shadow-strike-arena'),
    );
    final windows = <WindowsRecord>[];
    final last = <String, String>{};
    if (data.containsKey('windows')) {
      final rows = data['windows'] as List;
      _check(rows.isNotEmpty && rows.length <= 512);
      for (final row in rows) {
        final record = WindowsRecord.parse(row, ids, entries[row['game']]!);
        _check(
          !last.containsKey(record.game) ||
              compareAvailableVersion(last[record.game]!, record.version) == 1,
        );
        final pin = _shadow57;
        if (record.game == pin.game && record.version == pin.version) {
          _check(pin.row.entries.every((e) => record.row[e.key] == e.value));
        } else {
          _check(record.id != pin.id);
        }
        last[record.game] = record.version;
        windows.add(record);
      }
    }
    if (gram) {
      // Each Gram version ships as two full archives. No split platform
      // roll-forward and no mixing a private 0.1.1 install into this feed.
      _check(
        windows.isNotEmpty && windows.last.version == entries['gram']!.version,
      );
    }
    final feed = GameFeed._(
      data['revision'],
      entries,
      List.unmodifiable(windows),
    );
    if (previous != null) {
      _check(
        feed.revision >= previous.revision &&
            windows.length >= previous.windows.length,
      );
      for (var i = 0; i < previous.windows.length; i++) {
        _check(
          jsonEncode(windows[i].row) == jsonEncode(previous.windows[i].row),
        );
      }
      if (feed.revision == previous.revision) {
        _check(windows.length == previous.windows.length);
      }
      if (feed.revision == previous.revision) {
        _check(entries.length == previous.entries.length);
      }
      for (final old in previous.entries.values) {
        final next = entries[old.id]!;
        final order = compareAvailableVersion(old.version, next.version);
        _check(
          next.title == old.title &&
              (order == 0
                  ? jsonEncode(next.release.json) ==
                        jsonEncode(old.release.json)
                  : order == 1 &&
                        feed.revision > previous.revision &&
                        next.archive['digest'] != old.archive['digest']),
        );
      }
    }
    return feed;
  }
}

/// Optional, bounded history for skipped Linux updates. It may only supply
/// intermediate assets. The current game's authoritative record stays in
/// games.json, which also remains readable by clients without chain support.
class EosHistory {
  EosHistory._(this.revision, this.entries);
  final int revision;
  final Map<String, GameRecord> entries;
  static const limit = 8;
  static const empty =
      '{"schema":1,"channel":"development","revision":0,"games":[]}';

  factory EosHistory.parse(String text, {EosHistory? previous}) {
    _check(utf8.encode(text).length <= gameFeedLimit);
    final data = jsonDecode(text) as Map;
    _fields(data, {'schema', 'channel', 'revision', 'games'});
    final revision = data['revision'];
    final games = data['games'] as List;
    _check(
      data['schema'] is int &&
          data['schema'] == 1 &&
          data['channel'] == 'development' &&
          ((previous == null &&
                  revision is int &&
                  revision == 0 &&
                  games.isEmpty) ||
              (_positive(revision, 2147483647) && games.isNotEmpty)) &&
          games.length <= limit,
    );
    final ids = <int>{};
    final entries = <String, GameRecord>{};
    for (final row in games) {
      final game = GameRecord.parse(row, ids);
      final old = previous?.entries[game.version];
      _check(
        game.eos &&
            (entries.isEmpty ||
                compareAvailableVersion(entries.keys.last, game.version) ==
                    1) &&
            (old == null ||
                jsonEncode(old.release.json) == jsonEncode(game.release.json)),
      );
      entries[game.version] = game;
    }
    if (previous != null && previous.entries.isNotEmpty) {
      _check(
        revision >= previous.revision &&
            (revision == previous.revision
                ? jsonEncode(entries.keys.toList()) ==
                      jsonEncode(previous.entries.keys.toList())
                : compareAvailableVersion(
                        previous.entries.keys.last,
                        entries.keys.last,
                      ) ==
                      1),
      );
    }
    return EosHistory._(revision, Map.unmodifiable(entries));
  }
}
