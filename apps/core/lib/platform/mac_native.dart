import 'dart:io';

import 'package:flutter/services.dart' show MethodChannel;

import 'mac_posix.dart';
import '../domain/mac_release.dart';

class MacNative {
  static const _channel = MethodChannel('dev.khonager.core/mac');

  Future<void> mark(Directory app, MacRelease release) async {
    final success = await _channel.invokeMethod<bool>('mark', {
      'path': app.path,
      'receipt': '${release.id}:${release.build}:${release.digest}',
    });
    if (success != true) {
      throw const FileSystemException('Unable to mark download.');
    }
  }

  Future<MacInstalled> inspect(
    Directory app,
    MacRelease release, {
    required bool managed,
  }) async {
    if (!Platform.isMacOS) throw UnsupportedError('macOS is required.');
    const invalid = FormatException('App identity or version did not match.');
    final contents = '${app.path}/Contents';
    final executable = File('$contents/MacOS/${release.executable}');
    final info = File('$contents/Info.plist');
    for (final path in [app.path, contents, '$contents/MacOS']) {
      if (await FileSystemEntity.type(path, followLinks: false) !=
          FileSystemEntityType.directory) {
        throw invalid;
      }
    }
    for (final file in [info, executable]) {
      if (await FileSystemEntity.type(file.path, followLinks: false) !=
          FileSystemEntityType.file) {
        throw invalid;
      }
    }
    if (await info.length() > 1024 * 1024 ||
        (await executable.stat()).mode & 0x40 == 0) {
      throw invalid;
    }
    final fields = await _channel.invokeMapMethod<String, String>('inspect', {
      'path': app.path,
    });
    if (fields == null ||
        fields['CFBundleIdentifier'] != release.bundleId ||
        fields['CFBundleExecutable'] != release.executable ||
        fields['CFBundlePackageType'] != 'APPL') {
      throw invalid;
    }
    final build = int.tryParse('${fields['CFBundleVersion']}');
    final version = fields['CFBundleShortVersionString'];
    if (build == null || build < 0 || version is! String || version.isEmpty) {
      throw invalid;
    }
    switch (release.arch) {
      case 'universal2':
        await verifyMacUniversal(executable);
      case 'arm64':
        await verifyMacArm64(executable);
      default:
        throw invalid;
    }
    if (managed) {
      final receipt = (fields['receipt'] ?? '').split(':');
      if (receipt.length != 3 ||
          receipt[0] != release.id ||
          receipt[1] != '$build' ||
          !RegExp(r'^[0-9a-f]{64}$').hasMatch(receipt[2]) ||
          (build == release.build && receipt[2] != release.digest)) {
        throw invalid;
      }
    }
    return MacInstalled(build: build, version: version);
  }

  Future<void> requireIdle(Directory app, MacRelease release) async {
    if (await _channel.invokeMethod<bool>('idle', app.path) != true) {
      throw StateError('Close other copies of the app before updating.');
    }
  }

  Future<void> launch(Directory app) async {
    if (await _channel.invokeMethod<bool>('launch', app.path) != true) {
      throw const FileSystemException('macOS declined to open this app.');
    }
  }

  void activate(Directory candidate, Directory live, {required bool swap}) =>
      renameMacApp(candidate.path, live.path, swap);
}
