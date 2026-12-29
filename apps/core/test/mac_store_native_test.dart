import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import 'package:core_app/domain/mac_release.dart';
import 'package:core_app/platform/mac_archive.dart';
import 'package:core_app/platform/mac_native.dart';
import 'package:core_app/platform/mac_store.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final source = Platform.environment['CORE_MAC_NATIVE_ZIP'];
  if (source == null) return;
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'Mac host verifies, installs, swaps and retains a real signed app',
    () async {
      expect(Platform.isMacOS, isTrue);
      final archive = File(source);
      final hash = (await sha256.bind(archive.openRead()).single).toString();
      final size = await archive.length();
      final temp = await Directory.systemTemp.createTemp('core-mac-store-');
      addTearDown(() => temp.delete(recursive: true));
      final home = Directory(await temp.resolveSymbolicLinks());
      await _nativeHost(home);
      final apps = await Directory('${home.path}/Applications').create();
      final stage = await home.createTemp('fixture-');
      final original = await extractMacBundle(
        archive: archive,
        stage: stage,
        bundle: 'Core.app',
        size: size,
        digest: hash,
      );
      final live = await original.rename('${apps.path}/Core.app');
      final exe = '${live.path}/Contents/MacOS/Core';
      final plist = '${live.path}/Contents/Info.plist';
      final field = await Process.run('/usr/libexec/PlistBuddy', [
        '-c',
        'Print :CFBundleVersion',
        plist,
      ]);
      final build = int.parse((field.stdout as String).trim());
      final version = await Process.run('/usr/libexec/PlistBuddy', [
        '-c',
        'Print :CFBundleShortVersionString',
        plist,
      ]);
      MacRelease release(String id) => MacRelease(
        id: id,
        repo: 'khonager/core',
        tag: 'preview',
        filename: 'Core.zip',
        bundle: 'Core.app',
        bundleId: 'dev.khonager.core',
        executable: 'Core',
        version: (version.stdout as String).trim(),
        channel: 'development',
        commit: '0' * 40,
        size: size,
        digest: hash,
        assetId: 1,
        build: build,
      );
      final core = release('core'), other = release('fixture');
      final native = MacNative();
      expect((await native.inspect(live, core, managed: false)).build, build);
      final appStore = MacStore.forTesting(home: home);
      await appStore.install(other, archive);
      expect((await appStore.installed(other))!.build, build);
      final app = '${apps.path}/Core Library/Core.app';
      final policy = await Process.run('/usr/bin/xattr', [
        '-p',
        'com.apple.quarantine',
        app,
      ]);
      expect(policy.exitCode, 0);
      expect((policy.stdout as String).trim(), isNotEmpty);

      // Exercise the released, unmodified predecessor and a real ARM app ZIP.
      // No signing key, app launch or existing user profile is involved.
      final previousFeed = MacFeed.parse(
        await File('assets/macos-v1.json').readAsString(),
      );
      final prior = MacRelease.decode(
        jsonDecode(
          await File('test/fixtures/core-macos-preview-6.json').readAsString(),
        ),
      );
      final trans = previousFeed.entries['trans']!;
      final additional = MacFeed.parse(
        await File('assets/macos-apps-v2.json').readAsString(),
        apps: true,
      );
      final oldTip = MacRelease.decode(
        jsonDecode(
          await File('test/fixtures/tipstroke-macos-538.json').readAsString(),
        ),
      );
      final tip = previousFeed.entries['tipstroke']!;
      final unai = additional.entries['unai']!;
      final old = prior.build;
      expect(old, lessThan(build));
      final before = await extractMacBundle(
        archive: File(Platform.environment['CORE_MAC_OLD_ZIP']!),
        stage: await home.createTemp('prior-'),
        bundle: prior.bundle,
        size: prior.size,
        digest: prior.digest,
      );
      expect((await native.inspect(before, prior, managed: false)).build, old);
      await live.rename('${home.path}/new-fixture.app');
      await before.rename('${apps.path}/Core.app');
      await appStore.install(
        trans,
        File(Platform.environment['CORE_MAC_TRANS_ZIP']!),
      );
      expect((await appStore.installed(trans))!.build, trans.build);
      final oldArchive = File(
        Platform.environment['CORE_MAC_PREVIOUS_TIP_ZIP']!,
      );
      expect(tip.advances(oldTip), isTrue);
      await appStore.install(oldTip, oldArchive);
      expect((await appStore.installed(oldTip))!.build, oldTip.build);
      for (final (release, variable) in [
        (unai, 'CORE_MAC_UNAI_ZIP'),
        (tip, 'CORE_MAC_TIP_ZIP'),
      ]) {
        final zip = File(Platform.environment[variable]!);
        await appStore.install(release, zip);
        expect((await appStore.installed(release))!.version, release.version);
        final marked = await Process.run('/usr/bin/xattr', [
          '-p',
          'com.apple.quarantine',
          '${apps.path}/Core Library/${release.bundle}',
        ]);
        expect(marked.exitCode, 0);
        await expectLater(appStore.install(release, zip), throwsStateError);
      }
      final saved = await File(
        '${home.path}/save',
      ).writeAsString('old profile');
      final store = MacStore.forTesting(
        home: home,
        runningExecutable: exe,
        runningBuild: old,
      );
      expect((await store.installed(core))!.build, old);
      await store.install(core, archive);
      expect((await store.installed(core))!.build, build);
      final fallback = Directory(
        '${apps.path}/.core-managed/core/previous/Core.app',
      );
      expect((await native.inspect(fallback, core, managed: false)).build, old);
      final pending = File('${apps.path}/.core-managed/core/pending');
      expect(await pending.readAsString(), '$build');
      final reopened = MacStore.forTesting(
        home: home,
        runningExecutable: exe,
        runningBuild: build,
      );
      await reopened.confirmStartup();
      expect(await pending.exists(), isFalse);
      expect(await fallback.exists(), isTrue);
      expect(await saved.readAsString(), 'old profile');
      expect((await reopened.installed(trans))!.build, trans.build);
      expect((await reopened.installed(other))!.build, build);
      expect((await reopened.installed(unai))!.build, unai.build);
      final previousTip = Directory(
        '${apps.path}/.core-managed/tipstroke/previous/TipStroke.app',
      );
      expect(
        (await native.inspect(previousTip, oldTip, managed: true)).build,
        oldTip.build,
      );
      await expectLater(reopened.install(oldTip, oldArchive), throwsStateError);
      expect((await reopened.installed(tip))!.build, tip.build);
      await expectLater(reopened.install(core, archive), throwsStateError);
      await File(
        '$app/Contents/Resources/broken.txt',
      ).writeAsString('unexpected');
      await expectLater(
        appStore.installed(other),
        throwsA(isA<PlatformException>()),
      );
    },
    timeout: const Timeout(Duration(minutes: 8)),
  );
}

/// The flutter_tester runner has no app window. Exercise production Security
/// and quarantine code using a local Swift test runner with a temporary home.
Future<void> _nativeHost(Directory home) async {
  final source = await File(
    'macos/Runner/MainFlutterWindow.swift',
  ).readAsString();
  final checks = source
      .split('// BEGIN CORE MAC BUNDLE CHECKS')
      .last
      .split('// END CORE MAC BUNDLE CHECKS')
      .first;
  final main = File('${home.path}/main.swift');
  await main.writeAsString(
    checks +
        r'''
let args = CommandLine.arguments
if args[1] == "mark" {
  try MacBundleChecks.mark(args[2], args[3])
} else {
  let fields = try MacBundleChecks.inspect(args[2])
  FileHandle.standardOutput.write(try JSONSerialization.data(withJSONObject: fields))
}
''',
  );
  final cli = '${home.path}/inspect';
  final build = await Process.run('/usr/bin/swiftc', [main.path, '-o', cli]);
  expect(build.exitCode, 0, reason: build.stderr.toString());
  const channel = MethodChannel('dev.khonager.core/mac');
  final mock =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  mock.setMockMethodCallHandler(channel, (call) async {
    if (call.method == 'idle') return true;
    final args = call.arguments as Map;
    final result = await Process.run(cli, [
      call.method,
      args['path'] as String,
      if (call.method == 'mark') args['receipt'] as String,
    ]);
    if (result.exitCode != 0) {
      throw PlatformException(
        code: 'mac-verify',
        message: result.stderr.toString(),
      );
    }
    return call.method == 'mark' ? true : jsonDecode(result.stdout as String);
  });
  addTearDown(() => mock.setMockMethodCallHandler(channel, null));
}
