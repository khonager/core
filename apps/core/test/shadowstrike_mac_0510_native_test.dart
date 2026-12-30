// Standalone QA for the Core preview.8 managed Mac installer. Run on an
// isolated hosted macOS user only. This test does not change any OS policy.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:core_app/domain/mac_release.dart';
import 'package:core_app/platform/mac_native.dart';
import 'package:core_app/platform/mac_store.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _game = 'shadow-strike-arena';
const _app = 'ShadowStrikeArena.app';
const _before = '830f99dce68c9fac634043955d70a2b853797d07';
const _source = 'ba852b5400ada3986ff75a1e8a9464e33062eefa';
const _packs = {
  '0.5.8': 'e2965dc8cbaa3715823b6f96227efc0b336b3e92b4c60a244b1c6874f2de1a27',
  '0.5.10': '864935d2a63f1bde3a86d4e3ce81bf997e63f27b7053906701963cf19b5660d5',
};

Future<String> _sha(File file) async =>
    (await sha256.bind(file.openRead()).single).toString();

Future<File> _get(Uri uri, File output, int limit) async {
  // All input URLs are derived locally from fixed release and catalog pins.
  final result = await Process.run('/usr/bin/curl', [
    '-q',
    '--proto',
    '=https',
    '--proto-redir',
    '=https',
    '--fail',
    '--silent',
    '--location',
    '--max-redirs',
    '4',
    '--max-time',
    '120',
    '--connect-timeout',
    '15',
    '--max-filesize',
    '$limit',
    '--output',
    output.path,
    uri.toString(),
  ]);
  expect(
    result.exitCode,
    0,
    reason: 'Anonymous download failed for ${uri.pathSegments.last}',
  );
  expect(await output.length(), lessThanOrEqualTo(limit));
  return output;
}

Future<MacFeed> _feed(Directory home, String commit, MacFeed previous) async {
  expect(commit, matches(RegExp(r'^[a-f0-9]{40}$')));
  final file = await _get(
    Uri.https(
      'raw.githubusercontent.com',
      '/khonager/core/$commit/macos-v2.json',
    ),
    File('${home.path}/$commit.json'),
    256 * 1024,
  );
  return MacFeed.parse(await file.readAsString(), previous: previous);
}

Future<File> _archive(Directory home, MacRelease release) async {
  expect(release.repo, 'khonager/core');
  expect(release.id, _game);
  expect(release.channel, 'development');
  expect(release.arch, 'universal2');
  expect(release.bundle, _app);
  expect(release.bundleId, 'org.khonager.shadowstrikearena');
  expect(release.executable, 'ShadowStrikeArena');
  expect(
    release.filename,
    'ShadowStrikeArena-${release.version}-macOS-universal.zip',
  );
  final zip = await _get(
    release.url,
    File('${home.path}/${release.filename}'),
    release.size,
  );
  expect(await zip.length(), release.size);
  expect(await _sha(zip), release.digest);
  return zip;
}

// The only injected failure is the second rename. Candidate staging, the
// first rename, rollback and subsequent retry all use Core's actual code.
class _FailOnce extends MacNative {
  _FailOnce(this.live);
  final String live;
  bool failed = false;
  @override
  void activate(Directory candidate, Directory dest, {required bool swap}) {
    if (!failed && swap && dest.path == live) {
      failed = true;
      throw const FileSystemException('QA activation interrupted');
    }
    super.activate(candidate, dest, swap: swap);
  }
}

Future<void> _check(Directory app, MacRelease release) async {
  final row = await MacNative().inspect(app, release, managed: true);
  expect((row.version, row.build), (release.version, release.build));
  final pack = File('${app.path}/Contents/Resources/ShadowStrikeArena.pck');
  expect(await _sha(pack), _packs[release.version]);
  final mark = await Process.run('/usr/bin/xattr', [
    '-p',
    'com.apple.quarantine',
    app.path,
  ]);
  expect(mark.exitCode, 0);
  expect((mark.stdout as String).trim(), isNotEmpty);
}

Future<void> _launch(Directory home, Directory app) async {
  // Keep launch subject to LaunchServices / Gatekeeper. No direct executable
  // fallback, re-signing, xattr changes, or unattended approval of OS prompts.
  final log = File('${home.path}/verify.log');
  final out = File('${home.path}/stdout.log');
  final err = File('${home.path}/stderr.log');
  final process = await Process.start('/usr/bin/open', [
    '-W',
    '-n',
    '-a',
    app.path,
    '--env',
    'HOME=${home.path}',
    '--env',
    'CFFIXED_USER_HOME=${home.path}',
    '--env',
    'TMPDIR=${home.path}/',
    '--stdout',
    out.path,
    '--stderr',
    err.path,
    '--args',
    '--headless',
    '--fixed-fps',
    '60',
    '--quit-after',
    '900',
    '--log-file',
    log.path,
    '--',
    '--verify',
  ]);
  unawaited(process.stdout.drain<void>());
  unawaited(process.stderr.drain<void>());
  final status = await process.exitCode.timeout(
    const Duration(seconds: 75),
    onTimeout: () {
      process.kill(); // only the open process started by this test
      throw TimeoutException(
        'LaunchServices timed out. No approval or bypass attempted.',
      );
    },
  );
  expect(
    status,
    0,
    reason: 'LaunchServices declined or failed the quarantined launch',
  );
  final output = StringBuffer();
  for (final f in [out, err, log]) {
    if (!await f.exists()) continue;
    expect(await f.length(), lessThan(2 * 1024 * 1024));
    output.writeln(await f.readAsString());
  }
  final text = output.toString();
  expect(
    text.contains('SSA_VERIFY PASS tick=300'),
    isTrue,
    reason: 'No game success marker. Launch or Gatekeeper may have blocked the app.',
  );
  expect(text.contains('SCRIPT ERROR:'), isFalse);
  expect(text.contains('SSA_VERIFY FAIL'), isFalse);
}

Future<void> _bridge(Directory home, Directory live) async {
  final src = await File('macos/Runner/MainFlutterWindow.swift').readAsString();
  final checks = src
      .split('// BEGIN CORE MAC BUNDLE CHECKS')
      .last
      .split('// END CORE MAC BUNDLE CHECKS')
      .first;
  expect(
    sha256.convert(utf8.encode(checks)).toString(),
    '76c49958edbe5166d9bb4ae3efd2e5d3d76a491f22e7cc958043dabbd8edcaeb',
    reason: 'Test requires the genuine Core preview.8 bundle checks',
  );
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
  final compile = await Process.run('/usr/bin/swiftc', [main.path, '-o', cli]);
  expect(compile.exitCode, 0, reason: compile.stderr.toString());
  const channel = MethodChannel('dev.khonager.core/mac');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  var launching = false;
  messenger.setMockMethodCallHandler(channel, (call) async {
    if (call.method == 'idle' || call.method == 'launch') {
      if (call.arguments != live.path || launching) return false;
      // No game is started in this disposable directory before the final
      // launch. This fixture does not test AppKit busy-app detection.
      if (call.method == 'idle') return true;
      launching = true;
      try {
        await _launch(home, live);
        return true;
      } finally {
        launching = false;
      }
    }
    if (call.method != 'mark' && call.method != 'inspect') {
      throw MissingPluginException();
    }
    final args = call.arguments as Map;
    final path = args['path'] as String;
    if (!path.startsWith('${home.path}/Applications/') ||
        !path.endsWith('/$_app') ||
        await Directory(path).resolveSymbolicLinks() != path) {
      throw PlatformException(code: 'unexpected-app');
    }
    final result = await Process.run(cli, [
      call.method,
      path,
      if (call.method == 'mark') args['receipt'] as String,
    ]);
    if (result.exitCode != 0)
      throw PlatformException(code: 'bundle-verification');
    return call.method == 'mark' ? true : jsonDecode(result.stdout as String);
  });
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Core preview.8 managed Shadow Strike Arena 0.5.8 to 0.5.10', () async {
    expect(Platform.isMacOS, isTrue);
    final env = Platform.environment;
    expect(env['SOURCE'], _source);
    final asset = int.parse(env['MAC_ASSET_ID']!);
    final revision = int.parse(env['MAC_FEED_REVISION']!);
    expect(revision, greaterThan(25));
    final tmp = await Directory.systemTemp.createTemp('core-ssa-mac-');
    addTearDown(() => tmp.delete(recursive: true));
    final home = Directory(await tmp.resolveSymbolicLinks());
    final seed = MacFeed.parse(
      await File('assets/macos-v1.json').readAsString(),
    );
    final prior = await _feed(home, _before, seed);
    expect(prior.revision, 25);
    final after = await _feed(home, env['MAC_FEED_COMMIT']!, prior);
    expect(after.revision, revision);
    final old = prior.entries[_game]!;
    final next = after.entries[_game]!;
    expect(
      (old.version, old.build, old.tag, old.assetId, old.size),
      ('0.5.8', 5, 'mac-games-preview-17', 968880339, 63990619),
    );
    expect(old.commit, 'a3e07eaf7f9e89f99dafc7b40233625d6e93c364');
    expect(
      old.digest,
      '240f99253ed43b0373c7563881c2859aeb089a6edf62ec87dfacf98a33bb81e3',
    );
    expect(
      (next.version, next.build, next.tag, next.assetId, next.size),
      ('0.5.10', 7, 'mac-games-preview-19', asset, 63993865),
    );
    expect(next.commit, _source);
    expect(
      next.digest,
      '3a063fce872b5d6fedd9b5235750e0c33875942a12d3d0ea1f3263c3c0a57d43',
    );
    expect(next.advances(old), isTrue);
    final oldZip = await _archive(home, old);
    final newZip = await _archive(home, next);
    print(
      'PASS immutable macos-v2.json 25 -> $revision, anonymous ZIPs ${old.assetId} -> $asset',
    );
    final profile = File(
      '${home.path}/Library/Application Support/Godot/app_userdata/Shadow Strike Arena/profile.json',
    );
    await profile.parent.create(recursive: true);
    const marker = '{"volume":4,"sfx":6,"shake":false,"pad":false}';
    await profile.writeAsString(marker, flush: true);
    final live = Directory('${home.path}/Applications/Core Library/$_app');
    final work = Directory('${home.path}/Applications/.core-managed/$_game');
    final previous = Directory('${work.path}/previous/$_app');
    await _bridge(home, live);
    final fault = _FailOnce(live.path);
    final store = MacStore.forTesting(home: home, native: fault);
    expect(await store.installed(old), isNull);
    await store.install(old, oldZip);
    await _check(live, old);
    final before = (await store.installed(next))!;
    expect((before.version, before.build), ('0.5.8', 5));
    await expectLater(
      store.update(next, newZip, expected: before, isCurrent: () => true),
      throwsA(
        isA<FileSystemException>().having(
          (e) => e.message,
          'reason',
          'QA activation interrupted',
        ),
      ),
    );
    expect(fault.failed, isTrue);
    expect(await previous.exists(), isFalse);
    await _check(live, old);
    expect(await profile.readAsString(), marker);
    print(
      'PASS signed, quarantined 0.5.8 and rollback after injected activation failure',
    );
    final retry = MacStore.forTesting(home: home);
    await retry.update(next, newZip, expected: before, isCurrent: () => true);
    final reopened = MacStore.forTesting(home: home);
    await _check(live, next);
    await _check(previous, old);
    await expectLater(reopened.install(old, oldZip), throwsStateError);
    final active = (await reopened.installed(next))!;
    expect((active.version, active.build), ('0.5.10', 7));
    expect(await profile.readAsString(), marker);
    expect(work.listSync().where((e) => e.path.contains('/staging-')), isEmpty);
    print(
      'PASS native swap, retry, receipt, version, universal signatures, prior app, downgrade refusal and save marker',
    );
    await reopened.launch(next);
    expect(await profile.readAsString(), marker);
    // macOS can update quarantine flags itself after any successful launch.
    expect((await reopened.installed(next))!.build, next.build);
    print(
      'PASS managed LaunchServices path, SSA_VERIFY PASS tick=300, save marker intact',
    );
  }, timeout: const Timeout(Duration(minutes: 12)));
}
