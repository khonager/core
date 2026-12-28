// Build a candidate file locally after the publisher's native smoke test.
// This tool has no credentials or network access and never launches the app.
import 'dart:convert';
import 'dart:io';
import 'package:core_app/domain/mac_release.dart';
import 'package:core_app/platform/mac_archive.dart';
import 'package:core_app/platform/mac_posix.dart';

void check(bool ok, String message) {
  if (!ok) throw FormatException(message);
}

Map<String, dynamic> read(String file) =>
    jsonDecode(File(file).readAsStringSync());

Future<Map<String, dynamic>> candidate(
  String id,
  String releasePath,
  String refPath,
  File archive,
) async {
  final r = read(releasePath);
  final ref = read(refPath);
  final String tag = r['tag_name'];
  final String sha = ref['object']['sha'];
  final String zip = archive.uri.pathSegments.last;
  final asset = (r['assets'] as List).where((e) => e['name'] == zip).single;
  final repo = Uri.parse(r['html_url']).pathSegments.take(2).join('/');
  final base = 'https://api.github.com/repos/$repo';
  check(
    r['draft'] == false &&
        r['prerelease'] == true &&
        r['html_url'] == 'https://github.com/$repo/releases/tag/$tag' &&
        ref['ref'] == 'refs/tags/$tag' &&
        ref['object']['type'] == 'commit' &&
        ref['url'] == '$base/git/refs/tags/$tag' &&
        asset['state'] == 'uploaded' &&
        asset['url'] == '$base/releases/assets/${asset['id']}' &&
        asset['browser_download_url'] ==
            'https://github.com/$repo/releases/download/$tag/$zip' &&
        asset['size'] == await archive.length() &&
        asset['size'] <= 512 * 1024 * 1024 &&
        RegExp(r'^sha256:[0-9a-f]{64}$').hasMatch(asset['digest']),
    'Unexpected GitHub release metadata',
  );
  final bundle = await Process.run('python3', [
    '-c',
    r'''
import zipfile,sys,json,plistlib
with zipfile.ZipFile(sys.argv[1]) as z:
    choices=[n for n in z.namelist() if n.endswith('.app/Contents/Info.plist') and n.count('/')==2]
    assert len(choices)==1 and z.getinfo(choices[0]).file_size<1048576
    v=plistlib.loads(z.read(choices[0]))
    assert v['CFBundlePackageType']=='APPL'
    print(json.dumps(dict(bundle=choices[0].split('/')[0],bundleId=v['CFBundleIdentifier'],
      version=v['CFBundleShortVersionString'],build=int(v['CFBundleVersion']),executable=v['CFBundleExecutable'])))
''',
    archive.path,
  ]);
  check(bundle.exitCode == 0, 'Unrecognized app bundle');
  final row = <String, dynamic>{
    'id': id,
    'repo': repo,
    'tag': tag,
    'filename': zip,
    'commit': sha,
    'size': asset['size'],
    'assetId': asset['id'],
    'sha256': asset['digest'].substring(7),
    'channel': 'development',
    'arch': zip.endsWith('-arm64.zip') ? 'arm64' : 'universal2',
    ...jsonDecode(bundle.stdout) as Map<String, dynamic>,
  };
  final approved = MacRelease.decode(row);
  final stage = await Directory.systemTemp.createTemp('core-mac-publisher-');
  try {
    final app = await extractMacBundle(
      archive: archive,
      stage: stage,
      bundle: approved.bundle,
      size: approved.size,
      digest: approved.digest,
    );
    final exe = File('${app.path}/Contents/MacOS/${approved.executable}');
    check((await exe.stat()).mode & 0x40 != 0, 'Nonexecutable application');
    if (approved.arch == 'arm64') {
      await verifyMacArm64(exe);
    } else {
      await verifyMacUniversal(exe);
    }
    if (Platform.isMacOS) {
      final signed = await Process.run('/usr/bin/codesign', [
        '--verify',
        '--strict',
        '--deep',
        '--all-architectures',
        app.path,
      ]);
      check(signed.exitCode == 0, 'Invalid application seal');
    }
  } finally {
    await stage.delete(recursive: true);
  }
  stdout.writeln('Verified $id $tag (${approved.arch}) ${approved.digest}');
  return row;
}

Future<void> main(List<String> args) async {
  if (args.length < 6 || (args.length - 2) % 4 != 0) {
    stderr.writeln(
      'dart tool/publish_macos.dart OLD.json NEW.json ID RELEASE.json TAG_REF.json ARCHIVE.zip [...]',
    );
    exitCode = 64;
    return;
  }
  final output = File(args[1]);
  check(!await output.exists(), 'Output must be a new file');
  final raw = await File(args.first).readAsString();
  final apps = additionalMacApps.contains(args[2]);
  final seed = apps ? 'macos-apps-v2.json' : 'macos-v1.json';
  final destination = apps ? seed : 'macos-v2.json';
  final old = MacFeed.parse(
    raw,
    apps: apps,
    previous: MacFeed.parse(
      await File('assets/$seed').readAsString(),
      apps: apps,
    ),
  );
  final rows = {
    for (final row in jsonDecode(raw)['releases']) row['id'] as String: row,
  };
  final seen = <String>{};
  for (int i = 2; i < args.length; i += 4) {
    final id = args[i];
    check(additionalMacApps.contains(id) == apps, 'Do not mix Mac catalogs');
    check(seen.add(id), 'Duplicate project');
    final row = await candidate(
      id,
      args[i + 1],
      args[i + 2],
      File(args[i + 3]),
    );
    check(
      old.entries[id]?.same(MacRelease.decode(row)) != true,
      'Already current',
    );
    rows[id] = row;
  }
  final data = const JsonEncoder.withIndent('  ').convert({
    'schema': 'core-macos-1',
    'revision': old.revision + 1,
    'releases': rows.values.toList(),
  });
  MacFeed.parse(data, previous: old, apps: apps);
  await output.create(exclusive: true);
  await output.writeAsString('$data\n');
  stdout.writeln('Validated revision ${old.revision + 1} for $destination');
}
