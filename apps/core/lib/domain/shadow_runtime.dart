/// Each reviewed Linux build needs a native runtime beside the Godot
/// executable. The catalog cannot supply additional library names or hashes.
abstract final class ShadowRuntime {
  static const _project = 'shadow-strike-arena';
  static const _version = '0.6.0';
  static const archiveDigest =
      'sha256:9d3100d7a60a0830458041ecc35b172ff1edc620ddea5c43117b8ad99e758588';
  static const executable = 'ShadowStrikeArena-Linux/ShadowStrikeArena.x86_64';
  static const runnerDigest =
      'sha256:b82e14a8372e07ac58abf333459175bbe2c156e2c66258390dcc7adb4900a535';

  static const inventory = <String, String>{
    'ShadowStrikeArena-Linux/AUDIO.md':
        'sha256:2a6abf3f271ba55c140481c3c7e8b1d753882840fab2a2fb53a3124efb0a2b18',
    'ShadowStrikeArena-Linux/Barlow-OFL.txt':
        'sha256:186d750eb496a4c17a76385f82be6aea2ac1cf2de074a811d63786cf374ea73f',
    'ShadowStrikeArena-Linux/Cheetah-Godot-License.txt':
        'sha256:8970eb92ee054a6fb3b3de122895d20e69491c16d81d744386f6785cca48442d',
    'ShadowStrikeArena-Linux/Godot-License.txt':
        'sha256:b0435e3b3e4e55238f05f4b306f30524a1b2e20147810d436eaa554fa6855c80',
    'ShadowStrikeArena-Linux/Godot-Notices.txt':
        'sha256:6acd88cfabbcdca0e435cb90b2f90145e06bdd84231b63a420a9ee3585f1a07a',
    'ShadowStrikeArena-Linux/Inter-OFL.txt':
        'sha256:5b9321a4298cfeb6b34354164a1c3afc3db114569984c502b9b35d988fd58c57',
    'ShadowStrikeArena-Linux/PLAY.md':
        'sha256:020536a6419c014967587c8111bf8abc63ab5354a6de778778aa0fc9145d12b9',
    'ShadowStrikeArena-Linux/PurrNotices.txt':
        'sha256:85d03fcd8bcfac51244cdd292e46574fef2836b8c1109662619bea2fccd4bae1',
    'ShadowStrikeArena-Linux/ShadowStrikeArena.pck':
        'sha256:b53fee2ac8c986679ac2debeb9415b9d343d2bb26fffde4df2784c0329851c42',
    executable: runnerDigest,
    'ShadowStrikeArena-Linux/purr/game.so':
        'sha256:d4a379bd53928c69317b42f0c1d308611462d192bdecc42c9d7f1c1829e109ef',
    'ShadowStrikeArena-Linux/purr/godot.json':
        'sha256:3b9d31275d132e6f9fe4a51614dea75a42f55c4a198e1917fe267a3a1ffb65dc',
    'ShadowStrikeArena-Linux/purr/libpurr_embed.so':
        'sha256:4e686e41c2e734ce28274f1f6ec2799f5e12db021fc8082955d80fc237c89e89',
    'ShadowStrikeArena-Linux/purr/made-by':
        'sha256:a21ef92c23b9eb5f2a628ba8d351c4fc9b25722451bbf0aed6806cfdf68865dc',
    'ShadowStrikeArena-Linux/purr/schema.json':
        'sha256:826a7d215c9a673dd91c365cc9616e8f975e36e018bcbf3e0a9860ed5f687020',
    'ShadowStrikeArena-Linux/purr_godot.linux.x86_64.so':
        'sha256:7047e27563ef06f2eb6ae465f7507ee68726ba7163ea02a960bc97f463c18a86',
  };

  // The 0.6.1 package changes only the game pack and the play guide.
  // Keep the old inventory intact for existing receipts and rollback.
  static const pixelArchive =
      'sha256:df28c8365a6865f5238765da1e5417c2e22b62cdb5a1f5a94f1a7d19aa0dec6b';
  static final pixelInventory = Map<String, String>.unmodifiable({
    ...inventory,
    'ShadowStrikeArena-Linux/PLAY.md':
        'sha256:a84889871b0f0ee66bb84bc25fd593dde99063ad90224c7b1281b9367221f4c0',
    'ShadowStrikeArena-Linux/ShadowStrikeArena.pck':
        'sha256:6aa577e86ae0a635a3c84659082fbf8c307120347858a44cd9759db637d3899f',
  });

  static const protocol9Archive =
      'sha256:2b775b7f7c592a040fbd17ef00bd98c6710907a6a1141a7ca69fa3ae7263ad10';
  static final protocol9Inventory = Map<String, String>.unmodifiable({
    ...inventory,
    'ShadowStrikeArena-Linux/PLAY.md':
        'sha256:b6a398ebc147313534e518d73b953b565ac362f5a1c6164317189022d2590639',
    'ShadowStrikeArena-Linux/ShadowStrikeArena.pck':
        'sha256:adf709745331b6bc3dc8687be772892e0f021443d35c387fbf9190cd27502bad',
  });

  static const protocol10Archive =
      'sha256:4a3c2a43a445babb56e2edca5cc2f2e117f0a697f8ea98031df479a13305ba93';
  static final protocol10Inventory = Map<String, String>.unmodifiable({
    ...inventory,
    'ShadowStrikeArena-Linux/PLAY.md':
        'sha256:4550d46d7bb877567f97862f571801c2fb8c4cf4e93ab4010c8315a22ef7369a',
    'ShadowStrikeArena-Linux/ShadowStrikeArena.pck':
        'sha256:ce93e61d87f0ec987b6d354531d80ae16cdf788ad8328d6f545ad4e5e624345f',
  });

  static const protocol11Archive =
      'sha256:3e2b370136d1079b3c16c0e9845f85945bae5acaa50d933e95281fcc9a0b2f49';
  static final protocol11Inventory = Map<String, String>.unmodifiable({
    ...inventory,
    'ShadowStrikeArena-Linux/PLAY.md':
        'sha256:0dd3203d6d3fe08594921107550583e06143057923c39ed070c3c914a3a4437e',
    'ShadowStrikeArena-Linux/ShadowStrikeArena.pck':
        'sha256:fcd1bf19731c0824f3847ec300adc36d0c9fa966ed7f83dc4439eaa121047a4b',
  });

  static const protocol12Archive =
      'sha256:ab3d34f2f42727c8b93826db87d69caea6c8105073cd0b88615ea505a5c9f57e';
  static final protocol12Inventory = Map<String, String>.unmodifiable({
    ...inventory,
    'ShadowStrikeArena-Linux/PLAY.md':
        'sha256:887e98c4d9003c1bf73a151a71e993e80b08a4288701d368f42d69acee73b219',
    'ShadowStrikeArena-Linux/ShadowStrikeArena.pck':
        'sha256:efe9a85595d33103e639b539ff0b1f8193584b04c03457a8cf02042f6732102a',
  });

  static const protocol13Archive =
      'sha256:092cd50d1f6de3ab7857baa4a65be245578a56706f23c67f0fec3cb4a037c6a2';
  static final protocol13Inventory = Map<String, String>.unmodifiable({
    ...inventory,
    'ShadowStrikeArena-Linux/PLAY.md':
        'sha256:c502f1b9777beec9c9b7387b170ff73312092a24fa7443ed522f76944bede244',
    'ShadowStrikeArena-Linux/ShadowStrikeArena.pck':
        'sha256:10aa8e0b1a0d056ff575519b3051fd4768854f1a93b0d8c3b483332d1f1cac40',
  });

  static const protocol14Archive =
      'sha256:3676a353e84754261cc196d8116db5a59ef1625a22ad779bbddac4138a2b56cb';
  static final protocol14Inventory = Map<String, String>.unmodifiable({
    ...inventory,
    'ShadowStrikeArena-Linux/PLAY.md':
        'sha256:9b596be8a02759cce9c6805757062041a662cffb5da0d9c369e658f1d8056bf2',
    'ShadowStrikeArena-Linux/ShadowStrikeArena.pck':
        'sha256:ec8f8e5476e44d22f6528d22d0b826fc7d44b3a99fb26d90a9c3f0db014a3c53',
  });

  static const protocol15Archive =
      'sha256:efd4c0b7ad1676fa2ed54ed42e739391ed5ab28ef938fd2bb4f6d3d7a0657568';
  static final protocol15Inventory = Map<String, String>.unmodifiable({
    ...inventory,
    'ShadowStrikeArena-Linux/PLAY.md':
        'sha256:6b486e5c4449fb8d5e8566b086f8ed482527b42006b6526a637d785570c36c8f',
    'ShadowStrikeArena-Linux/ShadowStrikeArena.pck':
        'sha256:26944f99a2a39cb5d5792180ab0fa1988f2435940200ab6ff40079ce48458cd5',
  });

  static const protocol16Archive =
      'sha256:8b2fbba37317d148b8d27407ad04cda504c2adff036edf9f0e819c6cdc1d0bfe';
  static final protocol16Inventory = Map<String, String>.unmodifiable({
    ...inventory,
    'ShadowStrikeArena-Linux/PLAY.md':
        'sha256:a9920500693c71a4735a719a992521695688eb4ed71a8a84fe4cbb3c02e1ee3d',
    'ShadowStrikeArena-Linux/ShadowStrikeArena.pck':
        'sha256:29f90b7a7b7c15982666b59eb8812cbc6fd8af2843a3b0beef850778ebed2f3c',
  });

  static const release610Archive =
      'sha256:6eb9871f6d6e06aa9f8f590411a87b0e00778f7d43d061dc173f6363841e8950';
  static final release610Inventory = Map<String, String>.unmodifiable({
    ...inventory,
    'ShadowStrikeArena-Linux/PLAY.md':
        'sha256:2682c360da8794cc8a005c9b7739ee7e54aed1b9f7d8bd0072ff8e1fcc8bf58e',
    'ShadowStrikeArena-Linux/ShadowStrikeArena.pck':
        'sha256:dc92849ad6b5c34022c2fd59c6b75148678e32c2d57c8cd9abaabb96317c1f72',
  });

  static const release611Archive =
      'sha256:c3fe10b4bfd1b10a6a9b750f4685c1c8533c37128e012ae02dc994c5a0151bf5';
  static final release611Inventory = Map<String, String>.unmodifiable({
    ...inventory,
    'ShadowStrikeArena-Linux/PLAY.md':
        'sha256:fc614051bc79e918a9fbb71bdaa54bb37e7c79d7926eb7351106d7e6c94afe09',
    'ShadowStrikeArena-Linux/ShadowStrikeArena.pck':
        'sha256:abc5efd60eb21d7f7ea81c2dd178690c8d8e5468af88f0dd6fd0a85e4b222f5f',
  });

  static const release612Archive =
      'sha256:dc4105d860672cc618fed1b2c78de4b1c02829ca6fb55e4066d736feed848950';
  static final release612Inventory = Map<String, String>.unmodifiable({
    ...inventory,
    'ShadowStrikeArena-Linux/PLAY.md':
        'sha256:b893985da0cafdde1057ed179f90154f4ac3d8c2b221bd6e66e5a9fd5bf5522f',
    'ShadowStrikeArena-Linux/ShadowStrikeArena.pck':
        'sha256:e07b5929042789f04176afc6af83bf79168b6ac7c3aa3a845051b23d59429aa2',
  });

  static const release613Archive =
      'sha256:a4c385d66183cc2476c4c98291d63b5c3ce1fb4e45c874c493e21cb2d199c539';
  static final release613Inventory = Map<String, String>.unmodifiable({
    ...inventory,
    'ShadowStrikeArena-Linux/PLAY.md':
        'sha256:e0787e6f252fa90a4078b00ae9ac8e1d66e44503a74a8386f442c44861b06c69',
    'ShadowStrikeArena-Linux/ShadowStrikeArena.pck':
        'sha256:9b1d422ea03fe6cb744c5afc7874fa32cfd025c457305c03cf7aa87e9652d0a9',
  });

  static const release614Archive =
      'sha256:5d0076f3965fa18813e7b08ec5f58a5d9404d6edb7b58477984af813785cf303';
  static final release614Inventory = Map<String, String>.unmodifiable({
    ...inventory,
    'ShadowStrikeArena-Linux/PLAY.md':
        'sha256:3a4b844cc6824fb70a6e3350ed5b66be9d3167bcfcd93d2a43477ee02b0f5fdd',
    'ShadowStrikeArena-Linux/ShadowStrikeArena.pck':
        'sha256:2055061d7a478cf530ffac1c48ca46d62ec6c50ed29fbef8d06cde6010d00978',
  });

  static const release615Archive =
      'sha256:82b4e21e0a3ea07e30a3c87bc603a61b5410f491c82d6900f77215743924e9bd';
  static final release615Inventory = Map<String, String>.unmodifiable({
    ...inventory,
    'ShadowStrikeArena-Linux/PLAY.md':
        'sha256:35b437113e5448c21b84f80b38b9522e4f6c91d1ec23361f03f5f4921c6f47ca',
    'ShadowStrikeArena-Linux/ShadowStrikeArena.pck':
        'sha256:d69f552f328e3099e73a3561b050c4216e9aa8284c512bcf2bb004a8dd608a60',
  });

  static const release616Archive =
      'sha256:4ce89e23a984ec6f85f291db233d26486f7c534a80efc66939b3b9797cef43f0';
  static final release616Inventory = Map<String, String>.unmodifiable({
    ...inventory,
    'ShadowStrikeArena-Linux/PLAY.md':
        'sha256:1acd3c9e572dcf8f52ca7b5c1774bea942d234b3b778038598f0f811745a3021',
    'ShadowStrikeArena-Linux/ShadowStrikeArena.pck':
        'sha256:bcf2708bdede3b269bbd1e63731c3d396ca514e44a82c4c596d765be7ee0645b',
  });

  static const release617Archive =
      'sha256:2bb6da6bf75397dbd41027d434ebb297739ce89efe804a649088883fe6cb31be';
  static final release617Inventory = Map<String, String>.unmodifiable({
    ...inventory,
    'ShadowStrikeArena-Linux/PLAY.md':
        'sha256:5d3f20354aa23976f3c85cb9fb113d3d8dd1b7ece37c113c2639209d966874b1',
    'ShadowStrikeArena-Linux/ShadowStrikeArena.pck':
        'sha256:caa069aca308ee7bf1d6ca16c676ecf8fe668b8e830b624ab95b6dcc26bd76c3',
  });

  static const release618Archive =
      'sha256:6a3abb1abbabb8821cc23c16a9decd9cfa67a146f31dac7640045b61a1c399f1';
  static final release618Inventory = Map<String, String>.unmodifiable({
    ...inventory,
    'ShadowStrikeArena-Linux/PLAY.md':
        'sha256:b4a2c3eb505b8b9a1cdf77dd52c62585f53c669784408a9c0c1f52b7c7bc49a1',
    'ShadowStrikeArena-Linux/ShadowStrikeArena.pck':
        'sha256:30965bac6151b7b02686e1bef62f6f84106c2f3f0c3d2013364ad4d896c21630',
  });

  static const release619Archive =
      'sha256:ebdd45a25f91873bd22ceefc20a3fb35b35cdc9cb996e68e7041f73e6da4b6a1';
  static final release619Inventory = Map<String, String>.unmodifiable({
    ...inventory,
    'ShadowStrikeArena-Linux/PLAY.md':
        'sha256:9d343a87f7f4504a351127c83d6bf3e934fd480f5a64fd7eb7bfb0d7cbb2cfa7',
    'ShadowStrikeArena-Linux/ShadowStrikeArena.pck':
        'sha256:0778d5a8f075f366865fa17743b368ce3b96f8df101c35dddcd2dc73825a7c69',
  });

  static const release622Archive =
      'sha256:fdd49a5bad8a2650ffc95dabecb5174d3a97aa78f4f8aaf3018d62dc8a0f10eb';
  static final release622Inventory = Map<String, String>.unmodifiable({
    ...inventory,
    'ShadowStrikeArena-Linux/PLAY.md':
        'sha256:90d84991bb93fe39c72ca6bed05e6bd5bc29edc7d6078f40eff6f30ed4081b40',
    'ShadowStrikeArena-Linux/ShadowStrikeArena.pck':
        'sha256:3aac93de694ea3f93673bdd801c425d2ea0f5d3d7f286013f24042c75bd9da4d',
  });

  static const release623Archive =
      'sha256:8866b7bd7976565894728dc5c4d11f91500bb56443904c9be440d58d3395bee8';
  static final release623Inventory = Map<String, String>.unmodifiable({
    ...inventory,
    'ShadowStrikeArena-Linux/PLAY.md':
        'sha256:45db833790a03cd77f6d941483b3a4d0dbe0c80fd182fdfc3b5bf2748fb8f143',
    'ShadowStrikeArena-Linux/ShadowStrikeArena.pck':
        'sha256:f5ecd27f24c2c8c602c19c9e90f2ea8788703eee97425b753248ed806b5d9e82',
  });

  static const release625Archive =
      'sha256:37c78d101ea601de19ad5ef5ff5831af1ad4a96eb30932b43c13f7426ce1b1c4';
  static final release625Inventory = Map<String, String>.unmodifiable({
    ...inventory,
    'ShadowStrikeArena-Linux/PLAY.md':
        'sha256:b366b70e524a01dd82a1f1c1b8a86d801d405d1905730e23b12b5f40f81528b4',
    'ShadowStrikeArena-Linux/ShadowStrikeArena.pck':
        'sha256:d37045094a6974c819816b17b42f321d1d11b652931d669b0941485ad5bbaab1',
  });

  static const release626Archive =
      'sha256:2e048ff5b1fa48b64e0dfa3d4b517eb59a17d1322eeed1b3e84eae9281633960';
  static final release626Inventory = Map<String, String>.unmodifiable({
    ...inventory,
    'ShadowStrikeArena-Linux/PLAY.md':
        'sha256:322019b0004c53c0cc3cd21b51edc382490475452da647ac4f66ada1b10be3c8',
    'ShadowStrikeArena-Linux/ShadowStrikeArena.pck':
        'sha256:81719c5b085a5c8c2ccbe34f238a911e8a87d953a873e5f75c36dbc8a4bec732',
  });

  static bool knownArchive(String digest) =>
      digest == archiveDigest ||
      digest == pixelArchive ||
      digest == protocol9Archive ||
      digest == protocol10Archive ||
      digest == protocol11Archive ||
      digest == protocol12Archive ||
      digest == protocol13Archive ||
      digest == protocol14Archive ||
      digest == protocol15Archive ||
      digest == protocol16Archive ||
      digest == release610Archive ||
      digest == release611Archive ||
      digest == release612Archive ||
      digest == release613Archive ||
      digest == release614Archive ||
      digest == release615Archive ||
      digest == release616Archive ||
      digest == release617Archive ||
      digest == release618Archive ||
      digest == release619Archive ||
      digest == release622Archive ||
      digest == release623Archive ||
      digest == release625Archive ||
      digest == release626Archive;

  static bool _matches(String id, String version, String digest) {
    final release = id == _project && version == _version;
    final pixel = id == _project && version == '0.6.1';
    final protocol9 = id == _project && version == '0.6.2';
    final protocol10 = id == _project && version == '0.6.3';
    final protocol11 = id == _project && version == '0.6.4';
    final protocol12 = id == _project && version == '0.6.5';
    final protocol13 = id == _project && version == '0.6.6';
    final protocol14 = id == _project && version == '0.6.7';
    final protocol15 = id == _project && version == '0.6.8';
    final protocol16 = id == _project && version == '0.6.9';
    final release610 = id == _project && version == '0.6.10';
    final release611 = id == _project && version == '0.6.11';
    final release612 = id == _project && version == '0.6.12';
    final release613 = id == _project && version == '0.6.13';
    final release614 = id == _project && version == '0.6.14';
    final release615 = id == _project && version == '0.6.15';
    final release616 = id == _project && version == '0.6.16';
    final release617 = id == _project && version == '0.6.17';
    final release618 = id == _project && version == '0.6.18';
    final release619 = id == _project && version == '0.6.19';
    final release622 = id == _project && version == '0.6.22';
    final release623 = id == _project && version == '0.6.23';
    final release625 = id == _project && version == '0.6.25';
    final release626 = id == _project && version == '0.6.26';
    if (release626 != (digest == release626Archive) ||
        release625 != (digest == release625Archive) ||
        release623 != (digest == release623Archive) ||
        release622 != (digest == release622Archive) ||
        release619 != (digest == release619Archive) ||
        release618 != (digest == release618Archive) ||
        release617 != (digest == release617Archive) ||
        release616 != (digest == release616Archive) ||
        release615 != (digest == release615Archive) ||
        release614 != (digest == release614Archive) ||
        release613 != (digest == release613Archive) ||
        release612 != (digest == release612Archive) ||
        release611 != (digest == release611Archive) ||
        release610 != (digest == release610Archive) ||
        protocol16 != (digest == protocol16Archive) ||
        protocol15 != (digest == protocol15Archive) ||
        protocol14 != (digest == protocol14Archive) ||
        protocol13 != (digest == protocol13Archive) ||
        protocol12 != (digest == protocol12Archive) ||
        protocol11 != (digest == protocol11Archive) ||
        protocol10 != (digest == protocol10Archive) ||
        protocol9 != (digest == protocol9Archive) ||
        release != (digest == archiveDigest) ||
        pixel != (digest == pixelArchive)) {
      throw const FormatException('Unexpected Shadow Strike release identity.');
    }
    return release ||
        pixel ||
        protocol9 ||
        protocol10 ||
        protocol11 ||
        protocol12 ||
        protocol13 ||
        protocol14 ||
        protocol15 ||
        protocol16 ||
        release610 ||
        release611 ||
        release612 ||
        release613 ||
        release614 ||
        release615 ||
        release616 ||
        release617 ||
        release618 ||
        release619 ||
        release622 ||
        release623 ||
        release625 ||
        release626;
  }

  /// LinuxStore adds the runner separately. Other releases keep their
  /// original file requirements, including the earlier standalone game packs.
  static List<String> requiredFiles(
    String id,
    String version,
    String digest,
    List<String> base,
  ) {
    if (!_matches(id, version, digest)) return base;
    if (base.any(
      (path) => path == executable || !inventory.containsKey(path),
    )) {
      throw const FormatException('Unexpected Shadow Strike file requirement.');
    }
    return List<String>.unmodifiable(
      inventory.keys.where((path) => path != executable),
    );
  }

  /// Pass the hashes produced by extraction or reconstruction, before
  /// changing permissions, writing a receipt or switching the active release.
  static void verify(
    String id,
    String version,
    String digest,
    Map<String, String> files, {
    String entryPoint = executable,
  }) {
    if (!_matches(id, version, digest)) return;
    final expected = digest == release626Archive
        ? release626Inventory
        : digest == release625Archive
        ? release625Inventory
        : digest == release623Archive
        ? release623Inventory
        : digest == release622Archive
        ? release622Inventory
        : digest == release619Archive
        ? release619Inventory
        : digest == release618Archive
        ? release618Inventory
        : digest == release617Archive
        ? release617Inventory
        : digest == release616Archive
        ? release616Inventory
        : digest == release615Archive
        ? release615Inventory
        : digest == release614Archive
        ? release614Inventory
        : digest == release613Archive
        ? release613Inventory
        : digest == release612Archive
        ? release612Inventory
        : digest == release611Archive
        ? release611Inventory
        : digest == release610Archive
        ? release610Inventory
        : digest == protocol16Archive
        ? protocol16Inventory
        : digest == protocol15Archive
        ? protocol15Inventory
        : digest == protocol14Archive
        ? protocol14Inventory
        : digest == protocol13Archive
        ? protocol13Inventory
        : digest == protocol12Archive
        ? protocol12Inventory
        : digest == protocol11Archive
        ? protocol11Inventory
        : digest == protocol10Archive
        ? protocol10Inventory
        : digest == protocol9Archive
        ? protocol9Inventory
        : digest == pixelArchive
        ? pixelInventory
        : inventory;
    if (entryPoint != executable ||
        files.length != expected.length ||
        expected.entries.any((e) => files[e.key] != e.value)) {
      throw const FormatException('Invalid Shadow Strike runtime inventory.');
    }
  }
}
