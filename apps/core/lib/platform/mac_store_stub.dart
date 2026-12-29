import 'dart:io';
import '../domain/mac_release.dart';

class MacStore {
  MacStore({Directory? home});
  MacStore.atApplications(Directory apps);
  Future<MacInstalled?> installed(MacRelease release) async => null;
  Future<void> confirmStartup() async {}
  Future<void> launch(MacRelease release) async =>
      throw UnsupportedError('macOS required.');
  Future<void> requireIdle(MacRelease release) async =>
      throw UnsupportedError('macOS required.');
  Future<void> update(
    MacRelease release,
    File archive, {
    required MacInstalled expected,
    required bool Function() isCurrent,
  }) async => throw UnsupportedError('macOS required.');
  Future<void> install(
    MacRelease release,
    File archive, {
    bool Function()? isCurrent,
  }) async => throw UnsupportedError('macOS required.');
}
