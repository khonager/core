import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:core_app/platform/steam_grid.dart';
import 'package:core_app/platform/steam_shortcuts.dart';

// Also runnable with the standalone Dart SDK in a disposable profile.
void main() {
  const path =
      '/home/deck/.local/share/khonager-core/games/elemental/current/launch';
  const old = (launcher: path, name: SteamShortcuts.oldEos);
  const current = (launcher: path, name: SteamShortcuts.eos);
  const elsewhere = (
    launcher: '/elsewhere/current/launch',
    name: 'Another game',
  );
  const oldId = 0xad4f97d2,
      newId = 0x8e2460b6; // Independent CRC32 of quoted exe + title.
  void check(bool ok, String why) {
    if (!ok) throw StateError(why);
  }

  Uint8List single(SteamGame game) =>
      SteamShortcuts.append(SteamShortcuts.empty, [game]).data;
  int id(Uint8List data) => ByteData.sublistView(
    data,
  ).getUint32(latin1.decode(data).indexOf('appid\x00') + 6, Endian.little);
  Uint8List combine(List<Uint8List> rows) => Uint8List.fromList([
    ...SteamShortcuts.empty.take(11),
    for (final (i, r) in rows.indexed) ...[
      0,
      48 + i,
      0,
      ...r.skip(14).take(r.length - 16),
    ],
    8,
    8,
  ]);
  final original = single(old),
      plural = single(current),
      other = single(elsewhere);
  check(id(original) == oldId && id(plural) == newId, 'unexpected app ID');
  Uint8List played(Uint8List row) {
    final b = Uint8List.fromList(row);
    ByteData.sublistView(b).setUint32(
      latin1.decode(b).indexOf('LastPlayTime\x00') + 13,
      1700000000,
      Endian.little,
    );
    return b;
  }

  SteamPlan sync(Uint8List b, {bool protect = false}) => SteamShortcuts.append(
    b,
    [current],
    eosLauncher: path,
    hasArt: (id) => protect,
  );
  final repaired = sync(played(original));
  check(
    repaired.renamed == 1 && id(repaired.data) == oldId,
    'renamed ID changed',
  );
  check(
    latin1.decode(repaired.data).contains(SteamShortcuts.eos),
    'wrong label',
  );
  check(
    latin1.decode(repaired.data) ==
        latin1
            .decode(played(original))
            .replaceFirst(SteamShortcuts.oldEos, SteamShortcuts.eos),
    'playtime, mapping or launch path changed',
  );
  check(
    latin1.decode(sync(repaired.data).data) == latin1.decode(repaired.data),
    'repair repeated',
  );
  final pair = combine([played(original), plural, other]);
  final merged = sync(pair);
  check(
    merged.archived == 1 &&
        latin1.decode(merged.data) ==
            latin1.decode(combine([repaired.data, other])),
    'duplicate repair damaged another shortcut',
  );
  check(sync(merged.data).archived == 0, 'duplicate after resync');
  check(
    sync(pair, protect: true).review && sync(pair, protect: true).archived == 0,
    'custom grid artwork ignored',
  );
  final both = combine([played(original), played(plural)]);
  check(
    sync(both).review && latin1.decode(sync(both).data) == latin1.decode(both),
    'two histories merged',
  );
  final manual = Uint8List.fromList(
    latin1.encode(latin1.decode(original).replaceFirst('Core', 'Mine')),
  );
  final different = single((
    name: SteamShortcuts.eos,
    launcher: elsewhere.launcher,
  ));
  for (final b in [
    manual,
    different,
    combine([original, manual]),
  ]) {
    final run = sync(b);
    check(
      run.review && latin1.decode(run.data) == latin1.decode(b),
      'unverified entry changed',
    );
  }
  final custom = SteamShortcuts.append(SteamShortcuts.empty, [
    current,
  ], icon: (_, id) => '/custom/app.ico').data;
  final keep = SteamShortcuts.append(custom, [
    current,
  ], icon: (_, id) => '/wrong.png');
  check(latin1.decode(keep.data) == latin1.decode(custom), 'user icon changed');
  final dir = Directory.systemTemp.createTempSync('steam-grid-');
  try {
    final grid = SteamGrid(dir.path);
    final staged = File('${dir.path}/pending')..writeAsStringSync('staged');
    grid.publish(oldId, 'p', staged);
    final cover = File('${dir.path}/grid/${oldId}p.png');
    check(cover.readAsStringSync() == 'staged', 'wrong grid ID or file');
    final alt = File('${dir.path}/grid/${oldId}_hero.JPG')
      ..writeAsStringSync('mine');
    grid.publish(oldId, '_hero', staged);
    check(
      alt.readAsStringSync() == 'mine' &&
          !File(grid.path(oldId, '_hero')).existsSync(),
      'custom extension replaced',
    );
    final link = Link(grid.path(oldId, '_icon'))..createSync(alt.path);
    grid.publish(oldId, '_icon', staged);
    check(link.targetSync() == alt.path, 'art link overwritten');
    grid.dir.renameSync('${dir.path}/moved');
    Link(grid.dir.path).createSync('${dir.path}/moved');
    var refused = false;
    try {
      grid.publish(oldId, '_logo', staged);
    } on StateError {
      refused = true;
    }
    check(refused, 'followed redirected grid');
  } finally {
    dir.deleteSync(recursive: true);
  }
}
