import 'package:core_app/domain/project.dart';
import 'package:flutter_test/flutter_test.dart';

Release release(String tag, int day, {bool dev = false}) => Release({
  'tag_name': tag,
  'published_at': '2026-01-${day.toString().padLeft(2, '0')}',
  'prerelease': dev,
});

void main() {
  test('a replaced rolling APK can be ordered without inventing a count', () {
    final dev = release('dev', 5, dev: true);
    dev.json['body'] = 'Version: 0.1.3-dev.205';
    final state = ProjectState()..releases = [dev];
    expect(state.versionSummary('0.1.3-dev.205', true), contains('Up to date'));
    expect(
      state.versionSummary('0.1.3-dev.98', true),
      contains('Update available'),
    );
    expect(state.versionsBehind('0.1.3-dev.98', true), isNull);
    expect(state.versionSummary('0.1.2', true), contains('Update available'));
  });

  test('catalog ABI hints apply only to a single unlabelled APK', () {
    final dev = release('dev', 5, dev: true);
    final files = [
      {'name': 'TipStroke-dev.apk'},
    ];
    dev.json['assets'] = files;
    const arm = ['arm64-v8a'];
    expect(dev.matchingApks(arm), isEmpty);
    expect(dev.matchingApks(arm, singleApkAbis: arm), hasLength(1));
    expect(
      dev.matchingApks(['x86'], singleApkAbis: arm, allowUnknown: true),
      isEmpty,
    );
    files.add({'name': 'TipStroke-x86.apk'});
    expect(dev.matchingApks(arm, singleApkAbis: arm), isEmpty);
    files.removeAt(0);
    expect(dev.matchingApks(arm, singleApkAbis: arm), isEmpty);
  });

  test('install action compares the selected version with the device', () {
    final selected = release('v1.2.0', 5);
    expect(selected.installLabel(null), 'Install');
    expect(selected.installLabel('v1.2.0'), 'Reinstall');
    expect(selected.installLabel('1.1.9'), 'Upgrade');
    expect(selected.installLabel('1.2.0-dev.10'), 'Upgrade');
    expect(selected.installLabel('1.10.0'), 'Downgrade');
    expect(selected.installLabel('unknown'), 'Install this version');
    expect(selected.installLabel('1.2.0+42'), 'Install this version');
    final rolling = release('dev', 6, dev: true);
    expect(rolling.installLabel('1.2.0'), 'Install this version');
    rolling.json['name'] = 'Core 1.2.0-dev.10';
    expect(rolling.installLabel('1.2.0-dev.9'), 'Upgrade');
    expect(rolling.installLabel('1.2.0'), 'Downgrade');
  });

  test('reads APK versions from release notes and titles', () {
    final rolling = release('dev-latest', 5, dev: true);
    rolling.json['body'] = 'Version: `1.0.0-dev.12`';
    final named = release('dev-11-1', 4, dev: true);
    named.json['name'] = 'Trans 1.0.0-dev.11.1';
    final state = ProjectState()..releases = [rolling, named];
    expect(rolling.versionLabel, '1.0.0-dev.12');
    expect(state.versionsBehind('1.0.0-dev.12', true), 0);
    expect(state.versionsBehind('1.0.0-dev.11.1', true), 1);
  });

  test('counts releases rather than version number gaps, per channel', () {
    final state = ProjectState()
      ..releases = [
        release('v3.0.0', 5),
        release('v4.0.0-dev.9', 4, dev: true),
        release('v1.2.0', 3),
        release('v1.0.0', 1),
      ];
    expect(state.versionsBehind('1.0.0', false), 2);
    expect(state.versionsBehind('v3.0.0', false), 0);
    expect(state.versionsBehind('4.0.0-dev.9', true), 0);
    expect(state.versionsBehind('4.0.0-dev.9', false), isNull);
    expect(state.versionSummary('1.2.0', false), contains('1 version behind'));
    expect(state.versionSummary('3.0.0', false), contains('Up to date'));
  });

  test('unknown, rolling, and unmatched build identities are not current', () {
    final state = ProjectState()
      ..releases = [release('dev-latest', 5, dev: true), release('v1.0.0', 1)];
    expect(state.versionsBehind('dev-latest', true), isNull);
    expect(state.versionsBehind('1.0.0+2', false), isNull);
    expect(state.versionsBehind('0.1.0', false), isNull);
    expect(state.versionSummary('0.1.0', false), contains('Update available'));
    expect(
      state.versionSummary('2.0.0', false),
      contains('Installed version is newer'),
    );
    expect(state.versionSummary('1.0.0+2', false), contains('different build'));
    expect(state.versionSummary('1.0.0', true), contains('no version number'));
    state.releaseError = 'offline';
    expect(
      state.versionSummary('1.0.0', false),
      contains('Saved release data'),
    );
  });
}
