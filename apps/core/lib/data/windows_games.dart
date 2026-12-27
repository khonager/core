import 'dart:async';
import 'dart:ffi' show Abi;
import 'dart:io' hide Link;
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import '../domain/game_delivery.dart';
import '../domain/project.dart';
import '../platform/catalog_link.dart';
import '../platform/linux_archive.dart';
import 'lan_target.dart';
import 'library.dart';
import 'linux_download.dart';

// Public, reviewed x64 releases only. The remote peer has no input into the
// executable, folder, channel, digest, process arguments or release location.
const windowsTitles = {Item.odd: 'OddShift', Item.shadow: 'ShadowStrikeArena'};
const _titles = {
  ...windowsTitles,
  Item.elemental: 'elemental',
  Item.currents: 'Riverfold',
  Item.tipstroke: 'TipStroke',
};
const _tipFiles = {
  "data/app.so":
      "ae059ea40b540afed9e9c6d2deb3765e9f76bec8e4ffb9c80a81e4557b2490e6",
  "data/icudtl.dat":
      "325a86063d26334c2eabe1743cea073b612540fbf3d8fc2ef0b5708e3763a8c7",
  "data/flutter_assets/AssetManifest.bin":
      "e64fd2bf1ca3d65f7f4d4365514636b7ddc8f99c79fb2b8bca700e293a719224",
  "data/flutter_assets/FontManifest.json":
      "ac136eae1a99f790d45c57e5768d717e78dcc747de2b1f02730aaced7071682e",
  "data/flutter_assets/NativeAssetsManifest.json":
      "9548a31e4a048135c1d94f919328bfb62ae2c7bb3cab96557c7941daa97776cb",
  "data/flutter_assets/NOTICES.Z":
      "520a8af8838ffb281e54989154d65547d573ee60e57dd9a37675ff4d4e8d32ef",
  "data/flutter_assets/assets/brushes/android_presets.json":
      "56562e15d1e1dc5477dd94ab7a5ca7adb716e383e0b1de60b5aa293f75e24f4c",
  "data/flutter_assets/assets/brushes/new_tip_templates.json":
      "157f34b47f1765f1950487cd429c7c317ba34d5dc5317b4543a546b967bb691d",
  "data/flutter_assets/assets/fonts/Nunito-OFL.txt":
      "87e0b5393262ed4b7c1baa0c14f4ced89da7dc8144058bab34b7d28b53a2f0eb",
  "data/flutter_assets/assets/fonts/Nunito.ttf":
      "bb55a5ca5c2042335b3991af27c4d0705d0ef41cac6164ac737fd8f2a1e85207",
  "data/flutter_assets/fonts/MaterialIcons-Regular.otf":
      "398ff9b81a5fc03171804b844dc697a1a99487bf59f642360358f1d52f0df198",
  "data/flutter_assets/shaders/ink_sparkle.frag":
      "21975d71de6c4a6ef89eee193565b8d5583136ba5810565dbea3b4556fd70274",
  "data/flutter_assets/shaders/stretch_effect.frag":
      "bc7599dbbbaab310efe41520574138d21fb18a88c8fe4495ed79315309336f6f",
  "dartjni.dll":
      "15df5acb506449fdf0a6b82fb858c41a59f75db6a64dba4783fbd4d8b114638b",
  "flutter_windows.dll":
      "81d227453d4e34da29e399c62d615091ffc712e54fb2ec20010c1c95487e90b6",
  "share_plus_plugin.dll":
      "73b8be3f8ac4c9a6b0b1a9596f20cde16b2582b640e1b51c5790092de5a3f0d3",
  "tipstroke.exe":
      "445b68bdd95632f097c6d717acc1d8dcef5e9a8fcea9fa863c051909be721a31",
  "url_launcher_windows_plugin.dll":
      "5f50623673e35eb2b8f4da3d06b19831f87313920636e2f6824c136aba57cec7",
};
const _runner =
    '582330ed96d4981bc408e6db5cf2c46033c5e46c43254f229a6ab1ee1711f9eb';
const _builds = {
  Item.currents: {
    '0.1.0': (
      '9447384badf5fd0e8bb75f4824c83ec622b295a83cc6f7eecdcdc30516c7c4c5',
      '',
    ),
  },

  Item.tipstroke: {
    '0.1.2-preview.1': (
      '862f8367e8d7803fe54fe3df825b53acbf7cbe89b3290899b1865149d2d19d53',
      '',
    ),
  },
  Item.elemental: {
    '0.31.0': (
      'a5c99426a5734ab801b7828ea6ec14e60d4543ff27c73312a5b6cc13d95b5e10',
      'c503034178e1235074269b1f75226c5cc150d2dbbda466ac73b6eda373d626e5',
    ),
  },

  Item.odd: {
    '1.6.0': (
      'ecd2be25fa20302960cd228f2d4ffd4ca62ac7cbac69bdb848946f23561d1b6d',
      '2a71fce897f75f3c84cec53f4f58d9cf8353367968f2d2af4f9eb6b7e45befe5',
    ),
    '1.5.0': (
      '135f611ea94876cf29abe8d6bfb95532dc69979bdea8e67ee5bcdce9e1306fc6',
      '054aa10eb3deaf27b223d14c8d4931e679e6827b8b10109e9c0dd4b7b09af6fd',
    ),
  },
  Item.shadow: {
    '0.5.2': (
      '11ce2db87ac3b0500af877117cbf65ab7119f4899c5a84655e16fbb5aeb45869',
      'fc322376845cd9cd9d7bab4386768c4c27fdc43e3bc14ea0fa6da1418224d182',
    ),
    '0.5.1': (
      '0bb7b03fed2c16a5378e7d8e493d207d121a553558a94fffed320825d41495ee',
      '8fcc7fa4f7178d2499c8233f847d7440a95a5b277ce284845582a6bbac151bc1',
    ),
    '0.5.0': (
      '25fcbe83617de65208e51be768e6505b48795c975a323cc2457973605e43794e',
      '37e9287c6c24de71a879b8900df9e0084be50cfd89160bcb173c48e2182a7b5b',
    ),
  },
};

FileSystemEntityType _type(String path) =>
    FileSystemEntity.typeSync(path, followLinks: false);

class WindowsGames extends ChangeNotifier {
  WindowsGames(this.library, {Directory? profile}) : _profile = profile;
  final Library library;
  final Directory? _profile;
  LinuxDownload? _transfer;
  bool _disposed = false;
  bool get busy => _transfer != null;
  String status = '';
  void _show(String value) {
    status = value;
    if (!_disposed) notifyListeners();
  }

  void cancel() => _transfer?.cancel();
  @override
  void dispose() {
    _disposed = true;
    cancel();
    super.dispose();
  }

  Directory get _base {
    final local = Platform.environment['LOCALAPPDATA'] ?? '';
    require(
      _profile != null ||
          (Abi.current() == Abi.windowsX64 &&
              RegExp(r'^[A-Za-z]:\\').hasMatch(local)),
    );
    final parent = _profile ?? Directory(local);
    require(
      parent.isAbsolute && _type(parent.path) == FileSystemEntityType.directory,
    );
    final dir = Directory('${parent.path}/CoreManagedGames');
    if (_type(dir.path) == FileSystemEntityType.notFound) dir.createSync();
    require(_type(dir.path) == FileSystemEntityType.directory);
    return dir;
  }

  Map<String, (String, String)> _versions(Item item) => {
    for (final entry in (library.gameCatalog?.current.windows ?? []).reversed)
      if (entry.game == sharedProjects[item])
        entry.version: (entry.digest.substring(7), entry.pack.substring(7)),
    ..._builds[item]!,
  };
  LinuxBuild? localOffer(Project p, bool dev) {
    final embedded = offer(p, dev);
    if (embedded == null || !dev) return embedded;
    final fresh = library.gameCatalog?.current.windows
        .where((w) => w.game == p.id)
        .lastOrNull;
    if (fresh == null) return embedded;
    return LinuxBuild(
      version: fresh.version,
      dev: true,
      digest: fresh.digest,
      size: fresh.size,
      assetId: fresh.id,
      publicDownload: fresh.url,
    );
  }

  Directory _release(Item item, String version) {
    require(_versions(item).containsKey(version));
    return Directory('${_base.path}/${_titles[item]}-$version');
  }

  static Item? localItem(Project p) =>
      _titles.keys.where((i) => sharedProjects[i] == p.id).firstOrNull;
  static LinuxBuild? offer(Project p, bool dev) {
    final item = localItem(p);
    if (item == null || dev != (item != Item.odd)) return null;
    final version = _builds[item]!.keys.first;
    final digest = 'sha256:${_builds[item]![version]!.$1}';
    if (item == Item.tipstroke) {
      if (p.repository != 'khonager/TipStroke' ||
          p.windowsAsset !=
              'windows-v0.1.2-preview.1/TipStroke-Windows-x64.zip') {
        return null;
      }
      return LinuxBuild(
        version: version,
        dev: dev,
        size: 15139078,
        assetId: 876481859,
        digest: digest,
        publicDownload: Uri.parse(p.windowsDownload!),
      );
    }
    if (item == Item.currents) {
      final pin = p.gameDelivery?['windowsX64'];
      if (p.repository != 'khonager/Riverfold' ||
          p.linuxX64?['private'] != true ||
          pin?['tag'] != 'native-v0.1.0' ||
          pin?['id'] != 945215625 ||
          pin?['size'] != 38304013 ||
          pin?['digest'] != digest ||
          pin?['name'] != 'RiverfoldCurrents-0.1.0-Windows-x86_64.zip') {
        return null;
      }
      return LinuxBuild(
        version: version,
        dev: true,
        digest: digest,
        size: 38304013,
        assetId: 945215625,
      );
    }
    if (p.repository != 'khonager/core') return null;
    if (item == Item.elemental) {
      return LinuxBuild(
        version: version,
        dev: true,
        size: 296802431,
        assetId: 954628580,
        digest: digest,
        publicDownload: Uri.parse(
          'https://github.com/khonager/core/releases/download/elemental-0.31.0-dev.1/Elemental-Crossing-v0.31-Windows.zip',
        ),
      );
    }
    final spec = p.gameDelivery?['windowsX64'];
    final name = '${_titles[item]}-$version-Windows-x86_64.zip';
    final tag = '${p.id}-$version';
    if (spec == null ||
        spec['name'] != name ||
        spec['tag'] != tag ||
        spec['digest'] != digest ||
        spec['size'] is! int ||
        spec['size'] <= 0 ||
        spec['size'] > 128 * 1024 * 1024 ||
        spec['id'] is! int ||
        spec['id'] <= 0) {
      return null;
    }
    return LinuxBuild(
      version: version,
      dev: dev,
      size: spec['size'],
      assetId: spec['id'],
      digest: digest,
      publicDownload: Uri.parse('${p.githubUrl}/releases/download/$tag/$name'),
    );
  }

  Future<void> installLocal(Project p) async {
    require(
      library.device.windows &&
          !library.device.android &&
          (_profile != null || library.device.windowsX64) &&
          !busy &&
          !_disposed,
    );
    final item = localItem(p)!;
    final build = localOffer(p, library.prefersDevelopment(p))!;
    require(item != Item.currents || library.github.connected);
    final old = await installed(item);
    require(
      !busy &&
          !_disposed &&
          (old == null ||
              (compareAvailableVersion(old, build.version) ?? 0) > 0),
    );
    await _install(p, item, build, old, local: true);
  }

  Future<void> launchLocal(Project p, String version) async {
    require(library.device.windowsX64 && !library.device.android);
    final item = localItem(p)!;
    final exe = await _verify(_release(item, version), item, version);
    require(
      Platform.isWindows && library.device.windows && !_disposed && !busy,
    );
    await Process.start(
      exe.path,
      const [],
      workingDirectory: exe.parent.path,
      mode: ProcessStartMode.detached,
    );
  }

  String _folder(Item item, String version) => item == Item.elemental
      ? 'Elemental-Crossing-v${version.endsWith(".0") ? version.substring(0, version.length - 2) : version}-Windows'
      : '${_titles[item]}-Windows';

  Future<File> _tip(Directory dir) async {
    require(_type(dir.path) == FileSystemEntityType.directory);
    final files = {..._tipFiles};
    Future<void> check(Directory current, String prefix) async {
      for (final entity in current.listSync(followLinks: false)) {
        final path =
            prefix + entity.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
        if (entity is Directory) {
          require(files.keys.any((f) => f.startsWith('$path/')));
          await check(entity, '$path/');
        } else {
          require(
            entity is File &&
                files.remove(path) ==
                    (await sha256.bind(entity.openRead()).single).toString(),
          );
        }
      }
    }

    await check(dir, '');
    require(files.isEmpty);
    return File('${dir.path}/tipstroke.exe');
  }

  // Retain the exact private release as the offline source of file hashes.
  // No unauthenticated local receipt can authorize another executable.
  Future<File> _verifyCurrents(Directory release) async {
    const folder = 'Riverfold-Windows';
    final archive = File('${release.path}/package.zip');
    final directory = Directory('${release.path}/$folder');
    require(
      _type(release.path) == FileSystemEntityType.directory &&
          _type(archive.path) == FileSystemEntityType.file &&
          _type(directory.path) == FileSystemEntityType.directory,
    );
    final scratch = await _base.createTemp('.verify-');
    try {
      final hashes = await extractGame(
        archive: archive,
        target: scratch,
        files: {'$folder/Riverfold.exe', '$folder/Riverfold.pck'},
        size: 38304013,
        digest: 'sha256:${_builds[Item.currents]!["0.1.0"]!.$1}',
        cancelled: () => _disposed || _transfer?.cancelled == true,
      );
      final exe = File('${directory.path}/Riverfold.exe');
      for (final file in directory.listSync(followLinks: false)) {
        require(
          file is File &&
              hashes.remove('$folder/${file.uri.pathSegments.last}') ==
                  'sha256:${await sha256.bind(file.openRead()).single}',
        );
      }
      require(hashes.isEmpty);
      return exe;
    } finally {
      await scratch.delete(recursive: true);
    }
  }

  Future<File> _verify(Directory release, Item item, String version) async {
    final title = _titles[item]!;
    if (item == Item.currents) return _verifyCurrents(release);
    if (item == Item.tipstroke) return _tip(release);
    final folder = Directory('${release.path}/${_folder(item, version)}');
    require(
      _type(release.path) == FileSystemEntityType.directory &&
          _type(folder.path) == FileSystemEntityType.directory,
    );
    final allowed = {
      '$title.exe',
      '$title.pck',
      if (item == Item.elemental) ...[
        'LICENSE',
        'ELEMENTAL-LAB.md',
        'BOSS-DESIGN-NOTES.md',
        'TRAVELER-CREDITS.txt',
        'Asset Credits.txt',
        'Audio-Credits.txt',
      ] else ...[
        'Godot-License.txt',
        'Godot-Notices.txt',
        if (item == Item.odd) ...[
          'OFL-Barlow.txt',
          'OFL-Montserrat.txt',
        ] else ...[
          'Barlow-OFL.txt',
          'Inter-OFL.txt',
          if (version != '0.5.0') ...[
            'COMBOS.md',
            'AUDIO.md',
            'MOVES.md',
            'README.md',
            'APPLE.md',
            'LAN.md',
            'ANDROID.md',
          ],
        ],
      ],
    };
    for (final entry in folder.listSync(followLinks: false)) {
      require(entry is File && allowed.remove(entry.uri.pathSegments.last));
    }
    require(allowed.isEmpty);
    final exe = File('${folder.path}/$title.exe');
    final pack = File('${folder.path}/$title.pck');
    require(
      await exe.length() == 104544768 &&
          await pack.length() <
              (item == Item.elemental ? 400 : 32) * 1024 * 1024,
    );
    require(
      (await sha256.bind(exe.openRead()).single).toString() == _runner &&
          (await sha256.bind(pack.openRead()).single).toString() ==
              _versions(item)[version]!.$2,
    );
    return exe;
  }

  Future<String?> installed(Item item) async {
    for (final version in _versions(item).keys) {
      final dir = _release(item, version);
      if (_type(dir.path) == FileSystemEntityType.notFound) continue;
      await _verify(dir, item, version);
      return version;
    }
    return null;
  }

  Future<void> _install(
    Project project,
    Item item,
    LinuxBuild build,
    String? previous, {
    bool local = false,
  }) async {
    final transfer = _transfer = LinuxDownload(
      item == Item.currents ? library.github : library.publicGitHub,
      _base,
    );
    try {
      _show('Downloading ${project.name}…');
      final archive = await transfer.fetch(
        project,
        build,
        (bytes) => _show(
          'Downloading ${project.name} · ${bytes * 100 ~/ build.size}%',
        ),
      );
      require(!transfer.cancelled);
      _show('Verifying ${project.name}…');
      final stage = await _base.createTemp('.stage-');
      try {
        final title = _titles[item]!;
        await extractGame(
          archive: archive,
          target: stage,
          files: item == Item.tipstroke
              ? _tipFiles.keys.toSet()
              : {
                  '${_folder(item, build.version)}/$title.exe',
                  '${_folder(item, build.version)}/$title.pck',
                  if (item == Item.elemental)
                    '${_folder(item, build.version)}/LICENSE',
                },
          size: build.size,
          digest: build.digest,
          cancelled: () => transfer.cancelled,
        );
        if (item == Item.currents) {
          await archive.copy('${stage.path}/package.zip');
        }
        await _verify(stage, item, build.version);
        require(await installed(item) == previous);
        final finalDir = _release(item, build.version);
        require(
          !transfer.cancelled &&
              !_disposed &&
              library.prefersDevelopment(project) == build.dev &&
              localOffer(project, build.dev)?.digest == build.digest &&
              _type(finalDir.path) == FileSystemEntityType.notFound,
        );
        stage.renameSync(finalDir.path);
        _show(
          local
              ? 'Installed ${build.version}.'
              : '${project.name} ${build.version} installed. Choose Receive once to allow a launch.',
        );
        try {
          await archive.delete();
        } on FileSystemException {
          /* Verified cache can remain. */
        }
      } finally {
        if (_type(stage.path) == FileSystemEntityType.directory) {
          await stage.delete(recursive: true);
        }
      }
    } catch (_) {
      _show(
        transfer.cancelled
            ? 'Transfer cancelled.'
            : 'Could not verify or install the game. Previous files kept.',
      );
    } finally {
      _transfer = null;
      _show(status);
    }
  }

  Future<Target> target(Item item, Confirm approve) async {
    require(
      !busy &&
          windowsTitles.containsKey(item) &&
          library.device.windows &&
          (_profile != null || library.device.windowsX64) &&
          !library.device.android,
    );
    final project = library.projects.singleWhere(
      (p) => p.id == sharedProjects[item],
    );
    final dev = library.prefersDevelopment(project);
    final version = _builds[item]!.keys.first;
    final digest = 'sha256:${_builds[item]![version]!.$1}';
    final spec = project.gameDelivery!['windowsX64'];
    final current = localOffer(project, dev);
    require(current != null);
    final offered = current!.version;
    final bindingDigest = current.digest;
    require(
      project.repository == 'khonager/core' &&
          dev == project.distributionDev &&
          spec['tag'] == '${project.id}-$version' &&
          spec['digest'] == digest &&
          spec['name'] == '${_titles[item]}-$version-Windows-x86_64.zip',
    );
    // Installed titles remain available offline. An install or update also
    // needs the matching live GitHub release, asset ID, size and URL.
    LinuxBuild? build;
    if (offered != version) {
      build = current;
    } else if (await installed(item) != version) {
      final releases = await library.publicGitHub.releases(
        project,
        revalidate: true,
      );
      final route = GameDelivery.resolve(
        project,
        releases,
        TargetPlatform.windows,
        dev,
      );
      require(route != null && spec['size'] <= 128 * 1024 * 1024);
      build = LinuxBuild(
        version: version,
        dev: dev,
        digest: digest,
        size: spec['size'],
        assetId: spec['id'],
        publicDownload: Uri.parse(route!.url),
      );
    }
    bool ready() =>
        !busy &&
        !_disposed &&
        library.prefersDevelopment(project) == dev &&
        localOffer(project, dev)?.digest == bindingDigest;
    Future<Snapshot> inspect(Item i) async {
      require(i == item && ready());
      final old = await installed(i);
      require(ready());
      final upgrade =
          build != null &&
          (old == null || (compareAvailableVersion(old, offered) ?? 0) > 0);
      return Snapshot(
        '${project.id}/$dev/$old/$bindingDigest',
        installed: old,
        upgrade: upgrade ? offered : null,
        launchable: old != null,
      );
    }

    return Target(
      System.windows,
      {item: Permission.values.toSet()},
      inspect,
      (action, i, before, valid) async {
        require(
          i == item &&
              ready() &&
              before.binding ==
                  '${project.id}/$dev/${before.installed}/$bindingDigest',
        );
        if (action == Permission.launch) {
          final v = before.installed!;
          final file = await _verify(_release(item, v), item, v);
          require(await valid() && ready() && Platform.isWindows);
          await Process.start(
            file.path,
            const [],
            workingDirectory: file.parent.path,
            mode: ProcessStartMode.detached,
          );
          return Receipt.launchRequested;
        }
        require(
          build != null &&
              before.upgrade == offered &&
              action ==
                  (before.installed == null
                      ? Permission.install
                      : Permission.update) &&
              await valid() &&
              ready(),
        );
        unawaited(_install(project, item, build!, before.installed));
        return Receipt.queued;
      },
      approve,
      development: dev,
    );
  }
}
