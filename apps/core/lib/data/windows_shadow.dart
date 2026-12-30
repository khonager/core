part of 'windows_games.dart';

const _shadowRuntime = '0.6.0';

// The reviewed executable, PCK, notices and six runtime files are a single
// unit. Only these relative paths can load code for this build.
const _shadowInventory = <String, (int, String)>{
  'ShadowStrikeArena-Windows/AUDIO.md': (
    2943,
    '2a6abf3f271ba55c140481c3c7e8b1d753882840fab2a2fb53a3124efb0a2b18',
  ),
  'ShadowStrikeArena-Windows/Barlow-OFL.txt': (
    4377,
    '186d750eb496a4c17a76385f82be6aea2ac1cf2de074a811d63786cf374ea73f',
  ),
  'ShadowStrikeArena-Windows/Cheetah-Godot-License.txt': (
    1161,
    '8970eb92ee054a6fb3b3de122895d20e69491c16d81d744386f6785cca48442d',
  ),
  'ShadowStrikeArena-Windows/Godot-License.txt': (
    1149,
    'b0435e3b3e4e55238f05f4b306f30524a1b2e20147810d436eaa554fa6855c80',
  ),
  'ShadowStrikeArena-Windows/Godot-Notices.txt': (
    100339,
    '6acd88cfabbcdca0e435cb90b2f90145e06bdd84231b63a420a9ee3585f1a07a',
  ),
  'ShadowStrikeArena-Windows/Inter-OFL.txt': (
    4377,
    '5b9321a4298cfeb6b34354164a1c3afc3db114569984c502b9b35d988fd58c57',
  ),
  'ShadowStrikeArena-Windows/PLAY.md': (
    2052,
    '338f716559716eebcf2007ed1cb80faf425d19f45087407e7b826a7ec39fc339',
  ),
  'ShadowStrikeArena-Windows/PurrNotices.txt': (
    216375,
    '8009dfe8bc92958b49009f10faa06f7ae131e6c11b883766372aa9fc6e170e72',
  ),
  'ShadowStrikeArena-Windows/ShadowStrikeArena.exe': (
    104544768,
    '582330ed96d4981bc408e6db5cf2c46033c5e46c43254f229a6ab1ee1711f9eb',
  ),
  'ShadowStrikeArena-Windows/ShadowStrikeArena.pck': (
    9160080,
    'b53fee2ac8c986679ac2debeb9415b9d343d2bb26fffde4df2784c0329851c42',
  ),
  'ShadowStrikeArena-Windows/purr/game.dll': (
    1932288,
    'fa05f464502d176b3432a8cb4656e0b67d5ffdac084d39ab29f31601ca0ed140',
  ),
  'ShadowStrikeArena-Windows/purr/godot.json': (
    2083,
    '3b9d31275d132e6f9fe4a51614dea75a42f55c4a198e1917fe267a3a1ffb65dc',
  ),
  'ShadowStrikeArena-Windows/purr/made-by': (
    25,
    '21eb5ed7bdbd77c5a216ea499398d4bec42a6d61be3e2097efc8ee15aeb97b2c',
  ),
  'ShadowStrikeArena-Windows/purr/purr_embed.dll': (
    2305024,
    '0996794a229f86667caffd15b05f92f7c6c741e24765ff1dc3f6da6664330155',
  ),
  'ShadowStrikeArena-Windows/purr/schema.json': (
    29800,
    '826a7d215c9a673dd91c365cc9616e8f975e36e018bcbf3e0a9860ed5f687020',
  ),
  'ShadowStrikeArena-Windows/purr_godot.windows.x86_64.dll': (
    556032,
    '4e82362021a3c71e621adbe63a27c7c97bdb086b627b16c975afd136be4b4433',
  ),
};

// Called after WindowsGames has checked the release root and every component
// for unsafe links. Check again on each descent, including empty directories.
Future<File> _verifyShadow(Directory folder) async {
  final remaining = {..._shadowInventory};
  Future<void> check(Directory dir, String parent) async {
    checkWindowsFolder(dir);
    for (final entry in dir.listSync(followLinks: false)) {
      checkWindowsPath(entry.path);
      final path = '$parent/${_leaf(entry)}';
      if (entry is Directory) {
        require(path == 'ShadowStrikeArena-Windows/purr');
        await check(entry, path);
      } else {
        final expected = remaining.remove(path);
        require(entry is File && expected != null);
        final file = entry as File;
        require(
          await file.length() == expected!.$1 &&
              (await sha256.bind(file.openRead()).single).toString() ==
                  expected.$2,
        );
      }
    }
  }

  await check(folder, 'ShadowStrikeArena-Windows');
  require(remaining.isEmpty);
  return File(_under(folder.path, 'ShadowStrikeArena.exe'));
}
