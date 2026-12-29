import 'dart:convert';
import 'dart:typed_data';

typedef SteamGame = ({String name, String launcher});
typedef SteamPlan = ({
  int added,
  int renamed,
  int archived,
  bool review,
  Uint8List data,
});

class _Entry {
  _Entry(this.start);
  final int start;
  late int end;
  final fields = <String, Object>{};
  final spans = <String, (int, int)>{};
  final tags = <String>[];
  final changes = <String, String>{};
  bool skip = false, extra = false;
  int? get id => fields['appid'] as int?;
  String get path =>
      (fields['exe'] as String? ?? '').trim().replaceAll('"', '');
  int get played =>
      fields['lastplaytime'] is int ? fields['lastplaytime'] as int : -1;
  // Never retire an entry with use, customization or unrecognized tags.
  bool get pristine =>
      !extra &&
      played == 0 &&
      tags.length == 1 &&
      fields['icon'] == '' &&
      fields['ishidden'] == 0 &&
      fields['allowdesktopconfig'] == 1 &&
      fields['allowoverlay'] == 1 &&
      fields['openvr'] == 0 &&
      (fields['devkit'] ?? 0) == 0 &&
      (fields['flatpakappid'] ?? '') == '' &&
      (fields['devkitoverrideappid'] ?? 0) == 0 &&
      (fields['desktopshortcut'] ?? 0) == 0 &&
      (fields['devkitgameid'] ?? '') == '';
}

// Preserve the original bytes, including opaque fields, except for the exact
// strings we repair and the numeric list indices after archiving a duplicate.
class SteamShortcuts {
  SteamShortcuts._(this.bytes);

  final Uint8List bytes;
  final _rows = <_Entry>[];
  final _ids = <int, int>{};
  int _index = 0;
  static const eos = 'Elements of Survival';
  static const oldEos = 'Element of Survival';
  static const limit = 8 * 1024 * 1024;
  static final empty = Uint8List.fromList([
    0,
    ...utf8.encode('shortcuts'),
    0,
    8,
    8,
  ]);

  Never _invalid() =>
      throw const FormatException('Unsupported Steam shortcut file.');
  int _byte() => _index < bytes.length ? bytes[_index++] : _invalid();
  String _string() {
    final end = bytes.indexOf(0, _index);
    if (end < 0 || end - _index > 65535) _invalid();
    final value = utf8.decode(Uint8List.sublistView(bytes, _index, end));
    _index = end + 1;
    return value;
  }

  int _int() {
    if (_index + 4 > bytes.length) _invalid();
    final value = ByteData.sublistView(bytes).getUint32(_index, Endian.little);
    _index += 4;
    return value;
  }

  void _object(int depth, {_Entry? row, bool tags = false}) {
    if (depth > 6) _invalid();
    final keys = <String>{};
    while (true) {
      final type = _byte();
      if (type == 8) return;
      final key = _string().toLowerCase();
      if (keys.length >= 65536 || !keys.add(key)) _invalid();
      if (depth == 0) {
        if (type != 0 || key != '${_rows.length}' || _rows.length >= 10000) {
          _invalid();
        }
        final entry = _Entry(_index);
        _object(1, row: entry);
        entry.end = _index;
        _rows.add(entry);
        if (entry.id != null) {
          _ids.update(entry.id!, (n) => n + 1, ifAbsent: () => 1);
        }
        continue;
      }
      if (depth == 1 &&
          ((key == 'exe' && type != 1) || (key == 'appid' && type != 2))) {
        _invalid();
      }
      if (type == 0) {
        if (depth == 1 && key != "tags" || tags) row!.extra = true;
        _object(depth + 1, row: row, tags: depth == 1 && key == 'tags');
        continue;
      }
      final begin = _index;
      final Object value = switch (type) {
        1 => _string(),
        2 => _int(),
        _ => _invalid(),
      };
      if (depth == 1 &&
          const {
            'appid',
            'appname',
            'exe',
            'startdir',
            'shortcutpath',
            'launchoptions',
            'icon',
            'lastplaytime',
            'ishidden',
            'allowdesktopconfig',
            'allowoverlay',
            'openvr',
            'devkit',
            'devkitgameid',
            'flatpakappid',
            'devkitoverrideappid',
            'desktopshortcut',
          }.contains(key)) {
        row!.fields[key] = value;
        if (value is String) row.spans[key] = (begin, _index);
      } else if (tags && value is String) {
        row!.tags.add(value);
      } else if (depth == 1 || tags) {
        row!.extra = true;
      }
    }
  }

  static int _shortcutId(String exe, String name) {
    var crc = 0xffffffff;
    for (final byte in utf8.encode(exe + name)) {
      crc ^= byte;
      for (var k = 0; k < 8; k++) {
        crc = (crc >>> 1) ^ (crc.isOdd ? 0xedb88320 : 0);
      }
    }
    return (crc ^ 0xffffffff) | 0x80000000;
  }

  static SteamPlan append(
    Uint8List bytes,
    List<SteamGame> games, {
    String? eosLauncher,
    bool Function(int)? hasArt,
    String? Function(String, int)? icon,
  }) => SteamShortcuts._(bytes)._plan(games, eosLauncher, hasArt, icon);

  SteamPlan _plan(
    List<SteamGame> games,
    String? eosLauncher,
    bool Function(int)? hasArt,
    String? Function(String, int)? icon,
  ) {
    if (bytes.length > limit || _byte() != 0 || _string() != 'shortcuts') {
      _invalid();
    }
    _object(0);
    if (_byte() != 8 || _index != bytes.length) _invalid();
    var renamed = 0, archived = 0;
    var review = false;
    final additions =
        <({String name, String exe, String dir, int id, String icon})>[];
    final seen = <String>{};
    for (final game in games) {
      final path = game.launcher;
      if (!path.startsWith('/') ||
          !path.endsWith('/current/launch') ||
          path.split('/').any((p) => p == '.' || p == '..') ||
          !RegExp(r"^[/a-zA-Z0-9 _+.'-]{1,1024}$").hasMatch(path) ||
          game.name.isEmpty ||
          game.name.length > 128 ||
          RegExp(r'[\x00-\x1f]').hasMatch(game.name)) {
        _invalid();
      }
      if (!seen.add(path)) continue;
      final isEos = path == eosLauncher;
      final title = isEos ? eos : game.name;
      final names = {title, if (isEos) oldEos};
      final exe = '"$path"';
      final dir = '"${path.substring(0, path.lastIndexOf('/'))}"';
      final ids = {for (final n in names) _shortcutId(exe, n)};
      final same = _rows.where((e) => e.path == path).toList();
      final owned = same
          .where(
            (e) =>
                e.fields['exe'] == exe &&
                e.fields['startdir'] == dir &&
                e.fields['shortcutpath'] == '' &&
                e.fields['launchoptions'] == '' &&
                e.tags.contains('Core') &&
                names.contains(e.fields['appname']) &&
                ids.contains(e.id) &&
                _ids[e.id] == 1 &&
                (e.fields['appname'] == title ||
                    e.id == _shortcutId(exe, oldEos)),
          )
          .toList();
      if (isEos &&
          _rows.any(
            (e) => names.contains(e.fields['appname']) && !owned.contains(e),
          )) {
        review = true;
      }
      if (same.isEmpty) {
        // Never create a second EOS entry next to an unverified alias.
        if (isEos && review) continue;
        final id = _shortcutId(exe, title);
        if (_ids.containsKey(id)) _invalid();
        _ids[id] = 1;
        additions.add((
          name: title,
          exe: exe,
          dir: dir,
          id: id,
          icon: icon?.call(path, id) ?? '',
        ));
        continue;
      }
      if (owned.isEmpty) continue;
      if (owned.length > 1) {
        // Keep the established ID and its mappings. Only retire an unused,
        // fully verified second alias. Never merge play histories.
        final old = owned
            .where((e) => e.fields['appname'] == oldEos)
            .firstOrNull;
        final fresh = owned
            .where((e) => e.fields['appname'] == eos)
            .firstOrNull;
        if (review ||
            !isEos ||
            old == null ||
            fresh == null ||
            owned.length != 2 ||
            same.length != 2) {
          if (isEos) review = true;
          continue;
        }
        bool unused(_Entry r) => r.pristine && !(hasArt?.call(r.id!) ?? false);
        final retire = unused(fresh)
            ? fresh
            : unused(old)
            ? old
            : null;
        if (retire == null) {
          review = true;
          continue;
        }
        retire.skip = true;
        owned.remove(retire);
        archived++;
      }
      final row = owned.single;
      if (row.fields['appname'] != title) {
        row.changes['appname'] = title;
        renamed++;
      }
      final image = icon?.call(path, row.id!);
      if (row.fields['icon'] == '' && image != null) {
        row.changes['icon'] = image;
      }
    }
    final out = BytesBuilder();
    void string(String s) {
      out.add(utf8.encode(s));
      out.addByte(0);
    }

    void field(String k, String v) {
      out.addByte(1);
      string(k);
      string(v);
    }

    void number(String k, int v) {
      out.addByte(2);
      string(k);
      out.add(
        (ByteData(4)..setUint32(0, v, Endian.little)).buffer.asUint8List(),
      );
    }

    var count = 0;
    void begin() {
      if (count >= 10000) _invalid();
      out.addByte(0);
      string('${count++}');
    }

    out.addByte(0);
    string('shortcuts');
    for (final row in _rows) {
      if (row.skip) continue;
      begin();
      var pos = row.start;
      for (final entry in row.spans.entries) {
        final value = row.changes[entry.key];
        if (value == null) continue;
        out.add(Uint8List.sublistView(bytes, pos, entry.value.$1));
        string(value);
        pos = entry.value.$2;
      }
      out.add(Uint8List.sublistView(bytes, pos, row.end));
    }
    for (final game in additions) {
      begin();
      number('appid', game.id);
      field('AppName', game.name);
      field('Exe', game.exe);
      field('StartDir', game.dir);
      field('icon', game.icon);
      field('ShortcutPath', '');
      field('LaunchOptions', '');
      number('IsHidden', 0);
      number('AllowDesktopConfig', 1);
      number('AllowOverlay', 1);
      number('OpenVR', 0);
      number('LastPlayTime', 0);
      out.addByte(0);
      string('tags');
      field('0', 'Core');
      out.add([8, 8]);
    }
    out.add([8, 8]);
    if (out.length > limit) _invalid();
    return (
      added: additions.length,
      renamed: renamed,
      archived: archived,
      review: review,
      data: out.takeBytes(),
    );
  }
}
