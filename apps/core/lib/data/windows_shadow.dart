part of 'windows_games.dart';

const _shadowSources = {
  '0.6.0': '1e6202b3a5f2193d713d038198a15fd4a8ed914e',
  '0.6.1': 'df0337de3ce2011c0a738d605619437385d441a8',
  '0.6.2': '9ef0b5a7e0c039f405495678720a31a1e7eb9525',
  '0.6.3': '94add4dd7675a5783c217cd770082f48f5d2ee04',
  '0.6.4': 'a741bc99cfcb211eb4a8daaebda8937036ec346d',
  '0.6.5': 'bd3a84327b8739a83bcc5b53dd6898e0433991cb',
  '0.6.6': '124eaba9e7f0d22e8a4b66b77bd3b11b0715c398',
  '0.6.7': 'b720f85ab7a1ccb1717bdc84469a74544082c886',
  '0.6.8': '6f5b8bb4aae223d837be3d5c8bf41abe126888e7',
  '0.6.9': 'a929a5078fe35e0d149bb2fa6cb33a3f0c182ab4',
  '0.6.10': '8c6844e7f364ce6e4a96f67e374652bbed55ac7a',
  '0.6.11': 'ac6f2a55d92e309980886ffd358ba6e97e5f4555',
  '0.6.12': 'f63014dc95efb99b10d6aeeb84e266c5d41cd2d6',
  '0.6.13': '61c6084eae56d30b5c3dc806de1cf5da271f4589',
  '0.6.14': 'ccd0305dac9647c1b15ecf9ff7b44efc7a191a10',
  '0.6.15': 'd791ed6fcab5a0fea53dcd36b46eedcd7a8b3f74',
  '0.6.16': '66604ef6f169f4fe3adad58bc5641b5f4c8ba8cf',
  '0.6.17': '3ca35b810b9d949ac656e533299790b97db1ae91',
  '0.6.18': 'e698d1835a47075de586cec3fbb6bb41484b7285',
  '0.6.19': 'c55ab2b4bef4b0ef9d1c85d43f7bb3ea1ccaff68',
  '0.6.22': 'e36291123ad813ce4e48bf4993b95c9eb3d0e07b',
  '0.6.23': '5e7c67cccc554689f8d72cd184b0821136bb1a34',
  '0.6.25': '89f06c3817321ad34681d05587cd4baac65b1867',
  '0.6.26': '6a38ba974c247610a28279f41abd261d82e9b5cb',
};

// These 14 files are byte-identical across all reviewed ZIPs. Each release
// also requires its own matching game pack and guide.
const _sharedShadowFiles = <String, (int, String)>{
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
  'ShadowStrikeArena-Windows/PurrNotices.txt': (
    216375,
    '8009dfe8bc92958b49009f10faa06f7ae131e6c11b883766372aa9fc6e170e72',
  ),
  'ShadowStrikeArena-Windows/ShadowStrikeArena.exe': (
    104544768,
    '582330ed96d4981bc408e6db5cf2c46033c5e46c43254f229a6ab1ee1711f9eb',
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

const _shadowInventories = <String, Map<String, (int, String)>>{
  '0.6.0': {
    ..._sharedShadowFiles,
    'ShadowStrikeArena-Windows/PLAY.md': (
      2052,
      '338f716559716eebcf2007ed1cb80faf425d19f45087407e7b826a7ec39fc339',
    ),
    'ShadowStrikeArena-Windows/ShadowStrikeArena.pck': (
      9160080,
      'b53fee2ac8c986679ac2debeb9415b9d343d2bb26fffde4df2784c0329851c42',
    ),
  },
  '0.6.1': {
    ..._sharedShadowFiles,
    'ShadowStrikeArena-Windows/PLAY.md': (
      2422,
      '79f8f99ab2c0e9017d8aedbf6dce15a19569b17007d878ee9620097aa7177fc5',
    ),
    'ShadowStrikeArena-Windows/ShadowStrikeArena.pck': (
      13895748,
      '6aa577e86ae0a635a3c84659082fbf8c307120347858a44cd9759db637d3899f',
    ),
  },
  '0.6.2': {
    ..._sharedShadowFiles,
    'ShadowStrikeArena-Windows/PLAY.md': (
      2879,
      'a6765cc66e90ab85bbcfb28e8dab717bba7ef7d679352b0cfd529acf5cc9392f',
    ),
    'ShadowStrikeArena-Windows/ShadowStrikeArena.pck': (
      13897572,
      'adf709745331b6bc3dc8687be772892e0f021443d35c387fbf9190cd27502bad',
    ),
  },
  '0.6.3': {
    ..._sharedShadowFiles,
    'ShadowStrikeArena-Windows/PLAY.md': (
      3863,
      '571d55b057a82493a421777d0de43ad08cb073190cea074d8cd90abf5ea49b8a',
    ),
    'ShadowStrikeArena-Windows/ShadowStrikeArena.pck': (
      16781536,
      'ce93e61d87f0ec987b6d354531d80ae16cdf788ad8328d6f545ad4e5e624345f',
    ),
  },
  '0.6.4': {
    ..._sharedShadowFiles,
    'ShadowStrikeArena-Windows/PLAY.md': (
      3805,
      'a95dc415bf84254973404c337bb0f7b3b7eb3ccfc083b9e8cc6efd57147df77f',
    ),
    'ShadowStrikeArena-Windows/ShadowStrikeArena.pck': (
      16803132,
      'fcd1bf19731c0824f3847ec300adc36d0c9fa966ed7f83dc4439eaa121047a4b',
    ),
  },
  '0.6.5': {
    ..._sharedShadowFiles,
    'ShadowStrikeArena-Windows/PLAY.md': (
      3908,
      '1faf1fb0deb336a0a4484640b6b303f6680bc6e31c73d55ca484eb8ec290ac43',
    ),
    'ShadowStrikeArena-Windows/ShadowStrikeArena.pck': (
      16814872,
      'efe9a85595d33103e639b539ff0b1f8193584b04c03457a8cf02042f6732102a',
    ),
  },
  '0.6.6': {
    ..._sharedShadowFiles,
    'ShadowStrikeArena-Windows/PLAY.md': (
      4269,
      'ef320209aa5f1e209309fcf9619124f78f61b62680556e991bc408fa33e477a2',
    ),
    'ShadowStrikeArena-Windows/ShadowStrikeArena.pck': (
      16838460,
      '10aa8e0b1a0d056ff575519b3051fd4768854f1a93b0d8c3b483332d1f1cac40',
    ),
  },
  '0.6.7': {
    ..._sharedShadowFiles,
    'ShadowStrikeArena-Windows/PLAY.md': (
      4874,
      '51438d358c98e4dbc19c2d86c72a5b7d78e556fb323644140115ba4d67b439e0',
    ),
    'ShadowStrikeArena-Windows/ShadowStrikeArena.pck': (
      16849412,
      'ec8f8e5476e44d22f6528d22d0b826fc7d44b3a99fb26d90a9c3f0db014a3c53',
    ),
  },
  '0.6.8': {
    ..._sharedShadowFiles,
    'ShadowStrikeArena-Windows/PLAY.md': (
      5406,
      '745265df61e512992b44db9abae0b69dcaef4aa458bdd7d53edeccecff7b64bf',
    ),
    'ShadowStrikeArena-Windows/ShadowStrikeArena.pck': (
      16856704,
      '26944f99a2a39cb5d5792180ab0fa1988f2435940200ab6ff40079ce48458cd5',
    ),
  },
  '0.6.9': {
    ..._sharedShadowFiles,
    'ShadowStrikeArena-Windows/PLAY.md': (
      5554,
      'd605f4c5673edfa0c1bac8724c6d2831c2700518a7a29c769c5acb51ff3fdbff',
    ),
    'ShadowStrikeArena-Windows/ShadowStrikeArena.pck': (
      16861344,
      '29f90b7a7b7c15982666b59eb8812cbc6fd8af2843a3b0beef850778ebed2f3c',
    ),
  },
  '0.6.10': {
    ..._sharedShadowFiles,
    'ShadowStrikeArena-Windows/PLAY.md': (
      5706,
      '13108c6377f12f4ce640de9663ce96ad62148f1d4ecbb117fa06619c5f3e44a0',
    ),
    'ShadowStrikeArena-Windows/ShadowStrikeArena.pck': (
      16862048,
      'dc92849ad6b5c34022c2fd59c6b75148678e32c2d57c8cd9abaabb96317c1f72',
    ),
  },
  '0.6.11': {
    ..._sharedShadowFiles,
    'ShadowStrikeArena-Windows/PLAY.md': (
      5926,
      'c8aa5272da0dfcaabdf3a9847ff616789c6e0ccdf39891f46c4f6a26775dc9c5',
    ),
    'ShadowStrikeArena-Windows/ShadowStrikeArena.pck': (
      16991612,
      'abc5efd60eb21d7f7ea81c2dd178690c8d8e5468af88f0dd6fd0a85e4b222f5f',
    ),
  },
  '0.6.12': {
    ..._sharedShadowFiles,
    'ShadowStrikeArena-Windows/PLAY.md': (
      6145,
      '4672a895e9431c37d7df017de54fc64ca1fa3dda17f8cb9e822d25e7f62543e9',
    ),
    'ShadowStrikeArena-Windows/ShadowStrikeArena.pck': (
      17026136,
      'e07b5929042789f04176afc6af83bf79168b6ac7c3aa3a845051b23d59429aa2',
    ),
  },
  '0.6.13': {
    ..._sharedShadowFiles,
    'ShadowStrikeArena-Windows/PLAY.md': (
      6342,
      'd9bbb3a1554cf6efb46b3c39eab674f2d269990b30e4c2587a3b94d990888ca3',
    ),
    'ShadowStrikeArena-Windows/ShadowStrikeArena.pck': (
      17034368,
      '9b1d422ea03fe6cb744c5afc7874fa32cfd025c457305c03cf7aa87e9652d0a9',
    ),
  },
  '0.6.14': {
    ..._sharedShadowFiles,
    'ShadowStrikeArena-Windows/PLAY.md': (
      6566,
      '9506c9796d377d517a7a9041f941fbd4b20caa02b8db99f0b6415d356fda751f',
    ),
    'ShadowStrikeArena-Windows/ShadowStrikeArena.pck': (
      17042736,
      '2055061d7a478cf530ffac1c48ca46d62ec6c50ed29fbef8d06cde6010d00978',
    ),
  },
  '0.6.15': {
    ..._sharedShadowFiles,
    'ShadowStrikeArena-Windows/PLAY.md': (
      6722,
      'ea7a234c999979cf5c19f18a0ea8694a1f8601bff3d31dcbabedee5b1d8be761',
    ),
    'ShadowStrikeArena-Windows/ShadowStrikeArena.pck': (
      17112048,
      'd69f552f328e3099e73a3561b050c4216e9aa8284c512bcf2bb004a8dd608a60',
    ),
  },
  '0.6.16': {
    ..._sharedShadowFiles,
    'ShadowStrikeArena-Windows/PLAY.md': (
      6954,
      'bb5a05d6b9b5869ef9184deebc9d16353ba1c0079e2581b5128892d3dc794b85',
    ),
    'ShadowStrikeArena-Windows/ShadowStrikeArena.pck': (
      17112528,
      'bcf2708bdede3b269bbd1e63731c3d396ca514e44a82c4c596d765be7ee0645b',
    ),
  },
  '0.6.17': {
    ..._sharedShadowFiles,
    'ShadowStrikeArena-Windows/PLAY.md': (
      7203,
      'fd8cf043565ff7d2b2c4b2ab3c3118dcfaf07bb9b222111c957d86772c84b1bb',
    ),
    'ShadowStrikeArena-Windows/ShadowStrikeArena.pck': (
      17123856,
      'caa069aca308ee7bf1d6ca16c676ecf8fe668b8e830b624ab95b6dcc26bd76c3',
    ),
  },
  '0.6.18': {
    ..._sharedShadowFiles,
    'ShadowStrikeArena-Windows/PLAY.md': (
      7479,
      'e7219bc948bda254af1f64ba6fe6917584fff09545f3b2520eca891b90e8466f',
    ),
    'ShadowStrikeArena-Windows/ShadowStrikeArena.pck': (
      17128320,
      '30965bac6151b7b02686e1bef62f6f84106c2f3f0c3d2013364ad4d896c21630',
    ),
  },
  '0.6.19': {
    ..._sharedShadowFiles,
    'ShadowStrikeArena-Windows/PLAY.md': (
      7743,
      '9e777bd1857bdec73d99c05ce388cc20d6d1498edc5186e6acff0f377e4e0e3b',
    ),
    'ShadowStrikeArena-Windows/ShadowStrikeArena.pck': (
      17130256,
      '0778d5a8f075f366865fa17743b368ce3b96f8df101c35dddcd2dc73825a7c69',
    ),
  },
  '0.6.22': {
    ..._sharedShadowFiles,
    'ShadowStrikeArena-Windows/PLAY.md': (
      8753,
      'a744989ea5dbf2c74818c6500c779e1586f6c507cf7e4d36ed4cde842a11ae97',
    ),
    'ShadowStrikeArena-Windows/ShadowStrikeArena.pck': (
      17155580,
      '3aac93de694ea3f93673bdd801c425d2ea0f5d3d7f286013f24042c75bd9da4d',
    ),
  },
  '0.6.23': {
    ..._sharedShadowFiles,
    'ShadowStrikeArena-Windows/PLAY.md': (
      9031,
      'a1f2a78be7b786b8570b88998b3dc70fcc94cca9ea3ec925644fe80759820aea',
    ),
    'ShadowStrikeArena-Windows/ShadowStrikeArena.pck': (
      17169628,
      'f5ecd27f24c2c8c602c19c9e90f2ea8788703eee97425b753248ed806b5d9e82',
    ),
  },
  '0.6.25': {
    ..._sharedShadowFiles,
    'ShadowStrikeArena-Windows/PLAY.md': (
      9702,
      '3ac200fca05c6fe5b81bc3b81ee64a04b73cc989241d2a5ef86f3534f5d03b75',
    ),
    'ShadowStrikeArena-Windows/ShadowStrikeArena.pck': (
      17277588,
      'd37045094a6974c819816b17b42f321d1d11b652931d669b0941485ad5bbaab1',
    ),
  },
  '0.6.26': {
    ..._sharedShadowFiles,
    'ShadowStrikeArena-Windows/PLAY.md': (
      10049,
      '16a940a155152c17fe81e22ee07df7a2e0b119bf4d14082ec68e363fbf2eff30',
    ),
    'ShadowStrikeArena-Windows/ShadowStrikeArena.pck': (
      17372836,
      '81719c5b085a5c8c2ccbe34f238a911e8a87d953a873e5f75c36dbc8a4bec732',
    ),
  },
};

// Called after WindowsGames has checked the release root and every component
// for unsafe links. Check again on each descent, including empty directories.
Future<File> _verifyShadow(Directory folder, String version) async {
  final remaining = {..._shadowInventories[version]!};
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
