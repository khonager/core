import 'dart:convert';
import 'dart:typed_data';

typedef SteamGame = ({String name, String launcher});

// Valve Binary KeyValues. Parse only the documented subset used in
// shortcuts.vdf. Preserve every existing byte except the two closing markers.
class SteamShortcuts {
  SteamShortcuts._(this.bytes);

  final Uint8List bytes;
  final _paths = <String>{};
  final _ids = <int>{};
  int _index = 0, _count = 0;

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
    final result = utf8.decode(Uint8List.sublistView(bytes, _index, end));
    _index = end + 1;
    return result;
  }

  int _int() {
    if (_index + 4 > bytes.length) _invalid();
    final value = ByteData.sublistView(bytes).getUint32(_index, Endian.little);
    _index += 4;
    return value;
  }

  void _object(int depth) {
    if (depth > 6) _invalid();
    final keys = <String>{};
    while (true) {
      final type = _byte();
      if (type == 8) break;
      final key = _string().toLowerCase();
      if (keys.length >= 65536 || !keys.add(key)) _invalid();
      if (depth == 0) {
        if (type != 0 || key != '${_count++}' || _count > 10000) _invalid();
      }
      if (depth == 1 && key == 'exe') {
        if (type != 1) _invalid();
        _paths.add(_string().trim().replaceAll('"', ''));
      } else if (depth == 1 && key == 'appid') {
        if (type != 2) _invalid();
        _ids.add(_int());
      } else {
        switch (type) {
          case 0:
            _object(depth + 1);
          case 1:
            _string();
          case 2:
            _int();
          default:
            _invalid();
        }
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

  static ({int added, Uint8List data}) append(
    Uint8List bytes,
    List<SteamGame> games,
  ) => SteamShortcuts._(bytes)._append(games);

  ({int added, Uint8List data}) _append(List<SteamGame> games) {
    if (bytes.length > limit || _byte() != 0 || _string() != 'shortcuts') {
      _invalid();
    }
    _object(0);
    if (_byte() != 8 || _index != bytes.length) _invalid();
    final out = BytesBuilder()
      ..add(Uint8List.sublistView(bytes, 0, bytes.length - 2));
    void string(String value) {
      out.add(utf8.encode(value));
      out.addByte(0);
    }

    void field(String key, String value) {
      out.addByte(1);
      string(key);
      string(value);
    }

    void number(String key, int value) {
      out.addByte(2);
      string(key);
      out.add(
        (ByteData(4)..setUint32(0, value, Endian.little)).buffer.asUint8List(),
      );
    }

    var added = 0;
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
      if (!_paths.add(path)) continue;
      final exe = '"$path"';
      final id = _shortcutId(exe, game.name);
      if (!_ids.add(id) || _count >= 10000) _invalid();
      out.addByte(0);
      string('${_count++}');
      number('appid', id);
      field('AppName', game.name);
      field('Exe', exe);
      field('StartDir', '"${path.substring(0, path.lastIndexOf('/'))}"');
      for (final key in ['icon', 'ShortcutPath', 'LaunchOptions']) {
        field(key, '');
      }
      number('IsHidden', 0);
      number('AllowDesktopConfig', 1);
      number('AllowOverlay', 1);
      number('OpenVR', 0);
      number('LastPlayTime', 0);
      out.addByte(0);
      string('tags');
      field('0', 'Core');
      out.add([8, 8]);
      added++;
    }
    out.add([8, 8]);
    if (out.length > limit) _invalid();
    return (added: added, data: out.takeBytes());
  }
}
