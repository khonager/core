import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../platform/linux_self_update.dart';
import 'core_release.dart';
import 'github.dart';
import 'linux_download.dart';

/// The current game catalog ships inside Core. Only a verified Core release
/// can change executable paths, the approved repositories or game identities.
class CoreUpdater extends ChangeNotifier {
  CoreUpdater({
    required this.cache,
    GitHub? publicGitHub,
    this.quota,
    LinuxSelfUpdate? installer,
  }) : github = publicGitHub ?? GitHub(),
       installer = installer ?? LinuxSelfUpdate();

  final GitHub github;
  final Future<GitHub?> Function()? quota;
  final LinuxSelfUpdate installer;
  final Directory cache;
  LinuxBuild? offer;
  String? current;
  String? error;
  bool pending = false, checking = false, staging = false;
  LinuxDownload? _transfer;
  bool _disposed = false;
  int bytes = 0;
  bool get downloading => _transfer != null;
  bool get busy => staging || downloading;
  void cancel() => _transfer?.cancel();
  void _changed() {
    if (!_disposed) notifyListeners();
  }

  /// Called only after the library, bundled catalog and first frame are ready.
  Future<void> start() async {
    try {
      await installer.markReady();
      current = await installer.currentSha();
      if (current == null || _disposed) return;
      pending = await installer.pending();
      _changed();
      if (!_disposed) await check();
    } catch (_) {
      error = 'Core could not confirm this installation.';
      _changed();
    }
  }

  Future<void> check() async {
    final source = current;
    if (source == null || checking || pending || busy || _disposed) return;
    checking = true;
    error = null;
    offer = null;
    _changed();
    try {
      offer = await checkCoreMetadata(
        github,
        quota,
        (client) => checkCoreRelease(client, source),
      );
    } on GitHubException catch (e) {
      error = e.statusCode == 429 || github.rateLimited
          ? 'GitHub is limiting update checks. Try again later.'
          : 'Could not check for updates. Try again when online.';
    } catch (_) {
      error = 'Could not check for updates. Try again when online.';
    } finally {
      checking = false;
      _changed();
    }
  }

  Future<void> update() async {
    final build = offer;
    if (build == null || pending || checking || busy || _disposed) return;
    final download = _transfer = LinuxDownload(github, cache);
    bytes = 0;
    error = null;
    _changed();
    try {
      var received = 0;
      Future<File> fetch() => download.fetch(coreReleaseProject, build, (
        value,
      ) {
        received = value;
        if (value < bytes || value - bytes >= 131072 || value == build.size) {
          bytes = value;
          _changed();
        }
      });
      File archive;
      try {
        archive = await fetch();
      } catch (e) {
        // One resume only for an interrupted body. Never retry an HTTP
        // refusal, corrupt package, storage error or owner cancellation.
        final interrupted =
            e is TimeoutException ||
            e is SocketException ||
            (e is HttpException && e.message == 'Incomplete transfer.');
        if (!interrupted || received == 0 || download.cancelled || _disposed) {
          rethrow;
        }
        archive = await fetch();
      }
      if (_disposed || download.cancelled) return;
      _transfer = null;
      staging = true;
      _changed();
      await installer.stage(
        archive: archive,
        digest: build.digest,
        size: build.size,
        sha: build.sha!,
        version: build.version,
      );
      pending = await installer.pending();
      if (!pending) throw StateError('Missing staged update.');
      try {
        await archive.delete();
      } on FileSystemException {
        // An interrupted cache cleanup leaves a verified, reusable download.
      }
    } catch (e) {
      if (!download.cancelled || e is TimeoutException) {
        error = switch (e) {
          FileSystemException(osError: OSError(errorCode: 28 || 122)) =>
            'Core storage is full. Free space on the home drive and retry.',
          FileSystemException(osError: OSError(errorCode: 13 || 30 || 1)) =>
            'Core cannot write to its storage. Check permissions or a read-only drive.',
          FileSystemException() =>
            'Core storage is unavailable or busy. Close other copies and retry.',
          FormatException() =>
            'Core verification failed. The installed version was kept.',
          _ when staging =>
            'Core could not prepare the update. Restart Core and check again.',
          TimeoutException() || SocketException() =>
            'Core download interrupted. Check the connection and retry.',
          _ =>
            'Core download failed at ${bytes * 100 ~/ build.size}%. Check the connection and retry.',
        };
      }
    } finally {
      _transfer = null;
      staging = false;
      _changed();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    cancel();
    github.client.close();
    super.dispose();
  }
}
