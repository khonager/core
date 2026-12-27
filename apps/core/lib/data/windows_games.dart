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
const _runner =
    '582330ed96d4981bc408e6db5cf2c46033c5e46c43254f229a6ab1ee1711f9eb';
const _builds = {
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

  Directory _release(Item item, String version) {
    require(_builds[item]?.containsKey(version) == true);
    return Directory('${_base.path}/${windowsTitles[item]}-$version');
  }

  Future<File> _verify(Directory release, Item item, String version) async {
    final title = windowsTitles[item]!;
    final folder = Directory('${release.path}/$title-Windows');
    require(
      _type(release.path) == FileSystemEntityType.directory &&
          _type(folder.path) == FileSystemEntityType.directory,
    );
    final allowed = {
      '$title.exe',
      '$title.pck',
      'Godot-License.txt',
      'Godot-Notices.txt',
      if (item == Item.odd) ...[
        'OFL-Barlow.txt',
        'OFL-Montserrat.txt',
      ] else ...[
        'Barlow-OFL.txt',
        'Inter-OFL.txt',
        if (version == '0.5.1' || version == '0.5.2') ...[
          'COMBOS.md',
          'AUDIO.md',
          'MOVES.md',
          'README.md',
          'APPLE.md',
          'LAN.md',
          'ANDROID.md',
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
      await exe.length() == 104544768 && await pack.length() < 32 * 1024 * 1024,
    );
    require(
      (await sha256.bind(exe.openRead()).single).toString() == _runner &&
          (await sha256.bind(pack.openRead()).single).toString() ==
              _builds[item]![version]!.$2,
    );
    return exe;
  }

  Future<String?> installed(Item item) async {
    for (final version in _builds[item]!.keys) {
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
    String? previous,
  ) async {
    final transfer = _transfer = LinuxDownload(library.publicGitHub, _base);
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
        final title = windowsTitles[item]!;
        await extractGame(
          archive: archive,
          target: stage,
          files: {'$title-Windows/$title.exe', '$title-Windows/$title.pck'},
          size: build.size,
          digest: build.digest,
          cancelled: () => transfer.cancelled,
        );
        await _verify(stage, item, build.version);
        require(await installed(item) == previous);
        final finalDir = _release(item, build.version);
        require(
          !transfer.cancelled &&
              !_disposed &&
              library.prefersDevelopment(project) == build.dev &&
              _type(finalDir.path) == FileSystemEntityType.notFound,
        );
        stage.renameSync(finalDir.path);
        _show(
          '${project.name} ${build.version} installed. Choose Receive once to allow a launch.',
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
    require(!busy && windowsTitles.containsKey(item) && library.device.windows);
    final project = library.projects.singleWhere(
      (p) => p.id == sharedProjects[item],
    );
    final dev = library.prefersDevelopment(project);
    final version = _builds[item]!.keys.first;
    final digest = 'sha256:${_builds[item]![version]!.$1}';
    final spec = project.gameDelivery!['windowsX64'];
    require(
      project.repository == 'khonager/core' &&
          dev == project.distributionDev &&
          spec['tag'] == '${project.id}-$version' &&
          spec['digest'] == digest &&
          spec['name'] == '${windowsTitles[item]}-$version-Windows-x86_64.zip',
    );
    // Installed titles remain available offline. An install or update also
    // needs the matching live GitHub release, asset ID, size and URL.
    LinuxBuild? build;
    if (await installed(item) != version) {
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
        !busy && !_disposed && library.prefersDevelopment(project) == dev;
    Future<Snapshot> inspect(Item i) async {
      require(i == item && ready());
      final old = await installed(i);
      require(ready());
      final upgrade =
          build != null &&
          (old == null || (compareAvailableVersion(old, version) ?? 0) > 0);
      return Snapshot(
        '${project.id}/$dev/$old/$digest',
        installed: old,
        upgrade: upgrade ? version : null,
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
                  '${project.id}/$dev/${before.installed}/$digest',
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
              before.upgrade == version &&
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
