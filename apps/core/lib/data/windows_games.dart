import '../data/windows_snapshot.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:ffi' show Abi;
import 'dart:io' hide Link;
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import '../domain/game_delivery.dart';
import '../domain/game_feed.dart' show GameFeed;
import '../domain/project.dart';
import '../domain/windows_app.dart';
import '../platform/catalog_link.dart';
import '../platform/linux_archive.dart';
import 'lan_target.dart';
import 'library.dart';
import 'linux_download.dart';
import '../platform/windows_folders.dart';
part 'windows_locations.dart';
part 'windows_retention.dart';
part 'windows_cleanup.dart';
part 'windows_shadow.dart';

// Public, reviewed x64 releases only. The remote peer has no input into the
// executable, folder, channel, digest, process arguments or release location.
const windowsTitles = {Item.odd: 'OddShift', Item.shadow: 'ShadowStrikeArena'};
const _titles = {
  ...windowsTitles,
  Item.elemental: 'elemental',
  Item.currents: 'Riverfold',
  Item.gram: 'Gram',
  Item.unai: 'UNAI',
  Item.majika: 'Majika',
  Item.typesync: 'TypeSync',
  Item.trans: 'Trans',
  Item.glowferry: 'Glowferry',
  Item.pocket: 'PocketParade',
  Item.tipstroke: 'TipStroke',
};
const _tipLatest = '0.1.3-dev.220572505';
const _tipNewFiles = {
  "data/app.so":
      "18cc60c77a0492a0501da47852cd5ffe6e085977b833d4cfa2a6404faf37b790",
  "data/icudtl.dat":
      "325a86063d26334c2eabe1743cea073b612540fbf3d8fc2ef0b5708e3763a8c7",
  "data/flutter_assets/AssetManifest.bin":
      "d377ea53049688e97f2c9a3555fb22cacc260fe9a41eb5ddbc0c84f1d46d4951",
  "data/flutter_assets/FontManifest.json":
      "fa3f0815dbb306460e0e30ad7ef1c6e3fcdc7325d8b6cbb6c25e3003979acb4a",
  "data/flutter_assets/NativeAssetsManifest.json":
      "9548a31e4a048135c1d94f919328bfb62ae2c7bb3cab96557c7941daa97776cb",
  "data/flutter_assets/NOTICES.Z":
      "a0078644de1884da98eb706dfadb6576da4e1ffcf7b86a002bc52a5f5fa89b36",
  "data/flutter_assets/assets/privacy.txt":
      "0caa987e81e31d0c7a161e728876de96fa45e2353443252dec8e03c31c0e0b3f",
  "data/flutter_assets/assets/brushes/android_presets.json":
      "d0b75baacfa5d7dd16373fc3b458788f080775ead00f84c33221d09bc81b5c7a",
  "data/flutter_assets/assets/brushes/Experimental.tipbrushpack":
      "b6e7324c34b4b0ecdc2e1c6d64ee461505b7d689908c7c95d24eb97c5b5a1dea",
  "data/flutter_assets/assets/brushes/new_tip_templates.json":
      "157f34b47f1765f1950487cd429c7c317ba34d5dc5317b4543a546b967bb691d",
  "data/flutter_assets/assets/fonts/BebasNeue-OFL.txt":
      "cf4d21be658aa65e34932bacdd53495774a79619befe9ba91e4e8f239b0e0098",
  "data/flutter_assets/assets/fonts/BebasNeue.ttf":
      "08e4623805102d819f58601e46e345648846075e363b2ceb23313c2d1c83ec73",
  "data/flutter_assets/assets/fonts/Caveat-OFL.txt":
      "b586491304b9bde2b1f6cc96f8110ad9d4e559595121ff58e31c976c4143f3bc",
  "data/flutter_assets/assets/fonts/Caveat.ttf":
      "0bdb6b660482d31531b3945849fba5916b3ef8695da7024a9e6b9ee3c4157988",
  "data/flutter_assets/assets/fonts/Fraunces-OFL.txt":
      "aac513234f5855d252ec32518088849df76383175527794630e37e74fb53a72c",
  "data/flutter_assets/assets/fonts/Fraunces.ttf":
      "177ff6c0f14e5550a3c624247cd1189611d4eb65d000b14944c63d967958abbb",
  "data/flutter_assets/assets/fonts/LayerNumerals-OFL.txt":
      "aed8e1eeb0733ac9eb2ba271d4c99d6b059224771fe069ffce35a80b493e2638",
  "data/flutter_assets/assets/fonts/LayerNumerals.otf":
      "1e52f2e74de0c1cbfc77db8d0040b7bceb2c6b66b88f889428e016dc3f46a737",
  "data/flutter_assets/assets/fonts/Nunito-OFL.txt":
      "87e0b5393262ed4b7c1baa0c14f4ced89da7dc8144058bab34b7d28b53a2f0eb",
  "data/flutter_assets/assets/fonts/Nunito.ttf":
      "bb55a5ca5c2042335b3991af27c4d0705d0ef41cac6164ac737fd8f2a1e85207",
  "data/flutter_assets/assets/fonts/SpaceMono-OFL.txt":
      "1858a9ce1f3eedbacc71623841e1e6ab4703a225b2f13e6c846a319104e59588",
  "data/flutter_assets/assets/fonts/SpaceMono.ttf":
      "95837e182baeeada83368f7748db28357f0a1b75c6b84ff7065b5edf933c8e18",
  "data/flutter_assets/assets/icons/catalog.json":
      "0643ce6ae9240fd25180a63b47419417dc6c83c7ac97ec7bb5f130c6fe371f0e",
  "data/flutter_assets/assets/icons/light-pen.png":
      "e1d7da9ba0f3b3da8bcdd094f9b4c3ff78234ef229743028fe20037f9429fa66",
  "data/flutter_assets/assets/icons/twin-pages.png":
      "7cde88e4da75163415b8b83e711314e9d7cd11dc395199fce48837e1da2794f1",
  "data/flutter_assets/assets/samples/beacon.svg":
      "1bc55302669812daeacd13fae4db14a59e03cac47fc8e0bd62330b2fdee134f4",
  "data/flutter_assets/assets/samples/chart.tipstroke":
      "3ec1be6238f632b824ae436c4286cb8408eb622af2882bc1443dec4fc09b9069",
  "data/flutter_assets/assets/samples/garden.tipstroke":
      "d9a02b007cacb64948e0673e2585bf5dc3a86970d2475ae495572b780a4971a7",
  "data/flutter_assets/assets/samples/lake.tipstroke":
      "ea23687ade4a1fc41293ab461e2f84c74e76e47f58ca3c0411c95e92919c346f",
  "data/flutter_assets/assets/samples/moon.tipstroke":
      "cde247206f7eff192eb5ad95fd0600991f47193fa8a1abcfa98debae0e790bd8",
  "data/flutter_assets/assets/samples/orbit.tipstroke":
      "11bb5305fd9fcc72bb66b48dae44e3a94b92467973f4f2d8017a5bee15259edc",
  "data/flutter_assets/assets/samples/tide.tipstroke":
      "e7b7f9177c53adeb6309942714069c3992f560aaac83571fdae4d1527fbdc1da",
  "data/flutter_assets/assets/samples/wisp.tipstroke":
      "81983b7ec7c314c6b11886e5001962ac700e079e5c5bcd003169fbe0ebacc12e",
  "data/flutter_assets/assets/samples/covers/beacon.png":
      "24f6dc6ec0017f31c1e890a310a23ae87ff9f96acd6e4e657a7b63c08715974e",
  "data/flutter_assets/assets/samples/covers/chart.png":
      "0a4380385ee8be9adaf48555d4397186d96e5eff7204b0d19b725af800f5b0c0",
  "data/flutter_assets/assets/samples/covers/garden.png":
      "5af9c173ab3e5e17017b6905ee52e9b23f7ea028a492e1c8e2f7553e94612134",
  "data/flutter_assets/assets/samples/covers/lake.png":
      "ef55ad02932ffe332d331f95ed891bbca2e5d40a1d2755bebabe2ee1a50ff718",
  "data/flutter_assets/assets/samples/covers/moon.png":
      "cf0b932ff06dab8d6b39d1602ec8c56dbb60091e8becb52ebdbe47809e38f20b",
  "data/flutter_assets/assets/samples/covers/orbit.png":
      "71842c109586c18630fcbc8e1afa6553ce5c276270a7f4db3ee0532ff2b7b19e",
  "data/flutter_assets/assets/samples/covers/tide.png":
      "bbc38210cc72524672f53ac5eb1388f9d1f211f79f677165a7e764921e57e29d",
  "data/flutter_assets/assets/samples/covers/wisp.png":
      "85e17acc8b62a8b4ffca39c62a237c3532418dc381223da48af4f242feb58948",
  "data/flutter_assets/fonts/MaterialIcons-Regular.otf":
      "3c4f4a7c2441e34228a1bdacba8ffcc5ec04066fc2cf20c7cef714f556e4fb73",
  "data/flutter_assets/packages/record_web/assets/js/record.fixwebmduration.js":
      "c345ad5d2fffb357ada647b9b690693452a2001bc5912f1e9066876ce016399b",
  "data/flutter_assets/packages/record_web/assets/js/record.worklet.js":
      "ba7e0f4c841480ee78c0b54e7eadd44455b916fefdb07410ee46159d82dcc08e",
  "data/flutter_assets/shaders/ink_sparkle.frag":
      "21975d71de6c4a6ef89eee193565b8d5583136ba5810565dbea3b4556fd70274",
  "data/flutter_assets/shaders/soft_lab.frag":
      "df6941e360c39e7fb985b892178c83c4afc74d28284ea96283de61d0aab817ff",
  "data/flutter_assets/shaders/stretch_effect.frag":
      "bc7599dbbbaab310efe41520574138d21fb18a88c8fe4495ed79315309336f6f",
  "licenses/ffmpeg_kit_flutter_new_min/NOTICE.txt":
      "560945552d53e82744540d883792c660cd0210d83d7f6550b2c084abd2bc76ca",
  "licenses/ffmpeg_kit_flutter_new_min/FFmpeg/COPYING.LGPLv2.1":
      "246041b6ecf9bc32d718a62c57877c78b5eb397b6467e74ed7ae2626ab189c30",
  "licenses/ffmpeg_kit_flutter_new_min/FFmpeg/LICENSE.md":
      "e6dc72d5665a1ebd6dcc841de59278dad4ca77ecc47b03f1064a55c3e9ea8bb8",
  "licenses/ffmpeg_kit_flutter_new_min/ffmpeg-kit/FFTOOLS-CHANGES.txt":
      "c9f1b106786e02767bc411e63d6a8372da887a35b04d9f2776ee5e56947ec592",
  "licenses/ffmpeg_kit_flutter_new_min/ffmpeg-kit/LICENSE":
      "da7eabb7bafdf7d3ae5e9f223aa5bdc1eece45ac569dc21b3b037520b4464768",
  "licenses/ffmpeg_kit_flutter_new_min/third-party/mingw-w64-ucrt-x86_64-bzip2/LICENSE":
      "c6dbbf828498be844a89eaa3b84adbab3199e342eb5cb2ed2f0d4ba7ec0f38a3",
  "licenses/ffmpeg_kit_flutter_new_min/third-party/mingw-w64-ucrt-x86_64-libgcc/COPYING.RUNTIME":
      "9d6b43ce4d8de0c878bf16b54d8e7a10d9bd42b75178153e3af6a815bdc90f74",
  "licenses/ffmpeg_kit_flutter_new_min/third-party/mingw-w64-ucrt-x86_64-libgcc/COPYING3":
      "8ceb4b9ee5adedde47b31e975c1d90c73ad27b6b165a1dcd80c7c545eb65b903",
  "licenses/ffmpeg_kit_flutter_new_min/third-party/mingw-w64-ucrt-x86_64-libiconv/COPYING":
      "8ceb4b9ee5adedde47b31e975c1d90c73ad27b6b165a1dcd80c7c545eb65b903",
  "licenses/ffmpeg_kit_flutter_new_min/third-party/mingw-w64-ucrt-x86_64-libiconv/COPYING.LIB":
      "20e50fe7aae3e56378ebf0417d9de904f55a0e61e4df315333e632a4d3555d95",
  "licenses/ffmpeg_kit_flutter_new_min/third-party/mingw-w64-ucrt-x86_64-libiconv/README":
      "ff0400ffb0c3dace1a64012f4125f292a3fef58c5b8486c7f9ba0c01a0637f3c",
  "licenses/ffmpeg_kit_flutter_new_min/third-party/mingw-w64-ucrt-x86_64-libiconv/libcharset/COPYING.LIB":
      "20e50fe7aae3e56378ebf0417d9de904f55a0e61e4df315333e632a4d3555d95",
  "licenses/ffmpeg_kit_flutter_new_min/third-party/mingw-w64-ucrt-x86_64-libstdc++/COPYING.RUNTIME":
      "9d6b43ce4d8de0c878bf16b54d8e7a10d9bd42b75178153e3af6a815bdc90f74",
  "licenses/ffmpeg_kit_flutter_new_min/third-party/mingw-w64-ucrt-x86_64-libstdc++/COPYING3":
      "8ceb4b9ee5adedde47b31e975c1d90c73ad27b6b165a1dcd80c7c545eb65b903",
  "licenses/ffmpeg_kit_flutter_new_min/third-party/mingw-w64-ucrt-x86_64-libva/COPYING":
      "c86a782ee845b52472dae9b9d79fb915d333628ac0efe49cdce63644814931de",
  "licenses/ffmpeg_kit_flutter_new_min/third-party/mingw-w64-ucrt-x86_64-libwinpthread/COPYING":
      "63263614cdd29f2f93cba85e992f041b31f9fc7b4033692f31269489a8a1b177",
  "licenses/ffmpeg_kit_flutter_new_min/third-party/mingw-w64-ucrt-x86_64-xz/COPYING":
      "616a3ad264ce29b8f1cb97e53037b139d406899ca8d1f799651e17bfa09830b8",
  "licenses/ffmpeg_kit_flutter_new_min/third-party/mingw-w64-ucrt-x86_64-xz/COPYING.0BSD":
      "0b01625d853911cd0e2e088dcfb743261034a091bb379246cb25a14cc4c74bf1",
  "licenses/ffmpeg_kit_flutter_new_min/third-party/mingw-w64-ucrt-x86_64-xz/COPYING.GPLv2":
      "edaef632cbb643e4e7a221717a6c441a4c1a7c918e6e4d56debc3d8739b233f6",
  "licenses/ffmpeg_kit_flutter_new_min/third-party/mingw-w64-ucrt-x86_64-xz/COPYING.GPLv3":
      "3972dc9744f6499f0f9b2dbf76696f2ae7ad8af9b23dde66d6af86c9dfb36986",
  "licenses/ffmpeg_kit_flutter_new_min/third-party/mingw-w64-ucrt-x86_64-xz/COPYING.LGPLv2.1":
      "20e50fe7aae3e56378ebf0417d9de904f55a0e61e4df315333e632a4d3555d95",
  "licenses/ffmpeg_kit_flutter_new_min/third-party/mingw-w64-ucrt-x86_64-zlib/LICENSE":
      "e32ff4e00d9d94930537635291da39e7e612703334bf6fde8c7f1686fe8a45a2",
  "avcodec-63.dll":
      "21ea0629ca1009d588f47fd5a8a0df7ff69d337044f5cf3c479340ad22840549",
  "avdevice-63.dll":
      "98167f1a55ce1765a8beff48437ddd38ed872d7eefc2a905d08410bcbd969fd4",
  "avfilter-12.dll":
      "315bf771ceabe981bfea0bf3a349fad85ec4d15b70bff744e9fbbad77c4c79dc",
  "avformat-63.dll":
      "6fb072b6c51a2d530d8351fc45493d63d5c801e552eba477a4f3176b062d311a",
  "avutil-61.dll":
      "aa8977cd4236fadb7bb8762cf48d5dbf517ae465799f7270523df2c2675f211b",
  "dartjni.dll":
      "4fd44e556e812acec370c4c7c037d2107ca34d91dbe192b0b17fc104ae878f11",
  "ffmpeg_kit_flutter_new_min_plugin.dll":
      "3d41ae108c4fc8bfa6bc1485037b8373af6197cd94e62c2c941f907cb94a9be7",
  "flutter_windows.dll":
      "81d227453d4e34da29e399c62d615091ffc712e54fb2ec20010c1c95487e90b6",
  "libbz2-1.dll":
      "1790bf6473c9d48db14c1f0ee8124142327556d281299ea2a72ee361118ee01a",
  "libffmpegkit.dll":
      "3d81013c23c4b9a331d74dac8c3d0b824a67836d689a7cf5e269e2883bf3afb8",
  "libgcc_s_seh-1.dll":
      "44f6318f96eb2aaf6e90400bb1178ab6d55b01ae2cf24846d6b30d96e87e89dd",
  "libiconv-2.dll":
      "9824e9f78e76ad513e5ba0d697c60de2fb24a21c20922bc2f918c86998a08cab",
  "liblzma-5.dll":
      "90c5bf14d5d4effd1539807758553e0cf6cb843ef496f067dba05a216fc9980d",
  "libstdc++-6.dll":
      "098e4964e3c8179847f7a1c313d2e8020ca12df3f1d18878a417a8f54d41505a",
  "libva_win32.dll":
      "2721e9c28099699b6d723d3d56671ca46db21a5bdb9e2c41df516da17d6539b7",
  "libva.dll":
      "20591e45edfcbf7f4b5735f9096b19be9796b0f61d1ab041f39d2732357593ae",
  "libwinpthread-1.dll":
      "cba6809f1130894dc33f7b18e5952adb056fa0360dd9b304422917fc345319ab",
  "libz-1.dll":
      "934103c50623302548a1cf66fbc22f0029e4eb4556343252a505e2fc005e835f",
  "record_windows_plugin.dll":
      "7a69376de8604d5db8040ccc0f5ec945fd183aed8b1002d59fe32c6e468ec976",
  "share_plus_plugin.dll":
      "530318336b6ac255450739957aee3136670710b30b0ea82077d61648699c3f8c",
  "swresample-7.dll":
      "0aafc828bd551e941207c1f4c036ffb40d9eb02202ce5faaaebd77e94b2821da",
  "swscale-10.dll":
      "56ba459b0f807d5caf69bec345048e3deb1732aaac00f1c72c1d30e2979ca501",
  "TipStroke-build.json":
      "7ecf1fc637d6055a7e69f7ded8ef4d60d727693d26c5fc8c8239c7484bccc71c",
  "tipstroke.exe":
      "47b843e1c6eee170890b9e75af7afc04265844aed32624fd2e678b76f2afc3a3",
  "url_launcher_windows_plugin.dll":
      "de38693ab5dff1c74b87b43c03fa2fc4af6b788f5a6e70cafdade7b56d7f6e30",
};
Map<String, String> _tipInventory(String version) => switch (version) {
  _tipLatest => _tipNewFiles,
  '0.1.2-preview.1' => _tipFiles,
  _ => throw StateError('Unknown TipStroke release'),
};
const _tipFiles = {
  "data/app.so":
      "ae059ea40b540afed9e9c6d2deb3765e9f76bec8e4ffb9c80a81e4557b2490e6",
  "data/icudtl.dat":
      "325a86063d26334c2eabe1743cea073b612540fbf3d8fc2ef0b5708e3763a8c7",
  "data/flutter_assets/AssetManifest.bin":
      "e64fd2bf1ca3d65f7f4d4365514636b7ddc8f99c79fb2b8bca700e293a719224",
  "data/flutter_assets/FontManifest.json":
      "ac136eae1a99f790d45c57e5768d717e78dcc747de2b1f02730aaced7071682e",
  "data/flutter_assets/NativeAssetsManifest.json":
      "9548a31e4a048135c1d94f919328bfb62ae2c7bb3cab96557c7941daa97776cb",
  "data/flutter_assets/NOTICES.Z":
      "520a8af8838ffb281e54989154d65547d573ee60e57dd9a37675ff4d4e8d32ef",
  "data/flutter_assets/assets/brushes/android_presets.json":
      "56562e15d1e1dc5477dd94ab7a5ca7adb716e383e0b1de60b5aa293f75e24f4c",
  "data/flutter_assets/assets/brushes/new_tip_templates.json":
      "157f34b47f1765f1950487cd429c7c317ba34d5dc5317b4543a546b967bb691d",
  "data/flutter_assets/assets/fonts/Nunito-OFL.txt":
      "87e0b5393262ed4b7c1baa0c14f4ced89da7dc8144058bab34b7d28b53a2f0eb",
  "data/flutter_assets/assets/fonts/Nunito.ttf":
      "bb55a5ca5c2042335b3991af27c4d0705d0ef41cac6164ac737fd8f2a1e85207",
  "data/flutter_assets/fonts/MaterialIcons-Regular.otf":
      "398ff9b81a5fc03171804b844dc697a1a99487bf59f642360358f1d52f0df198",
  "data/flutter_assets/shaders/ink_sparkle.frag":
      "21975d71de6c4a6ef89eee193565b8d5583136ba5810565dbea3b4556fd70274",
  "data/flutter_assets/shaders/stretch_effect.frag":
      "bc7599dbbbaab310efe41520574138d21fb18a88c8fe4495ed79315309336f6f",
  "dartjni.dll":
      "15df5acb506449fdf0a6b82fb858c41a59f75db6a64dba4783fbd4d8b114638b",
  "flutter_windows.dll":
      "81d227453d4e34da29e399c62d615091ffc712e54fb2ec20010c1c95487e90b6",
  "share_plus_plugin.dll":
      "73b8be3f8ac4c9a6b0b1a9596f20cde16b2582b640e1b51c5790092de5a3f0d3",
  "tipstroke.exe":
      "445b68bdd95632f097c6d717acc1d8dcef5e9a8fcea9fa863c051909be721a31",
  "url_launcher_windows_plugin.dll":
      "5f50623673e35eb2b8f4da3d06b19831f87313920636e2f6824c136aba57cec7",
};
const _runner =
    '582330ed96d4981bc408e6db5cf2c46033c5e46c43254f229a6ab1ee1711f9eb';
// Keep Stable as the default and preserve the 1.5 and 1.6 receipts.
const _oddDev = '1.7.0-dev.1';
const _oddDevHashes = (
  '8d2523d7e3b0161b62ca9f61b532e6acab1a0c5c57344a946ca2a1ee62e0f7a4',
  'f248b012f279b31e37153ec3e81b1905501889dec55edcc25ccb51726de39eb6',
);
const _oddDevDocs = {
  'README.md':
      '79ae065195e653cafc6d13793b1650a6cbd512ccd3ff5db9a411bd6f13126b0f',
  'Godot-License.txt':
      'b0435e3b3e4e55238f05f4b306f30524a1b2e20147810d436eaa554fa6855c80',
  'Godot-Notices.txt':
      '6acd88cfabbcdca0e435cb90b2f90145e06bdd84231b63a420a9ee3585f1a07a',
  'OFL-Barlow.txt':
      '186d750eb496a4c17a76385f82be6aea2ac1cf2de074a811d63786cf374ea73f',
  'OFL-Montserrat.txt':
      '8b7141c03fa4f8d44e6345d5d4931709290f0f67875e452e95ac1fd3a027802e',
};
const _builds = {
  Item.pocket: {
    '0.1.0': (
      '4d6620cf6cfabf6fea0548febd4df1e715d699a4d232b87bf857ed163156c7ae',
      '22e813fb565cc1cdd021f007204735876fcd26e606fdc348b5d51c718efa39cd',
    ),
  },
  Item.gram: {
    '0.1.1': (
      '61422fedc519a805a50981f426b477c9644b095b08a1bb91b74b3ec7d9cc5f12',
      '',
    ),
  },
  Item.currents: {
    '0.1.0': (
      '9447384badf5fd0e8bb75f4824c83ec622b295a83cc6f7eecdcdc30516c7c4c5',
      '',
    ),
  },

  Item.tipstroke: {
    _tipLatest: (
      'db371cf1fa03aac62f202d32a5d8965ec2743446d21891a709bec7b9911b0378',
      '',
    ),
    '0.1.2-preview.1': (
      '862f8367e8d7803fe54fe3df825b53acbf7cbe89b3290899b1865149d2d19d53',
      '',
    ),
  },
  Item.elemental: {
    '0.31.0': (
      'a5c99426a5734ab801b7828ea6ec14e60d4543ff27c73312a5b6cc13d95b5e10',
      'c503034178e1235074269b1f75226c5cc150d2dbbda466ac73b6eda373d626e5',
    ),
  },

  Item.odd: {
    '1.6.0': (
      'ecd2be25fa20302960cd228f2d4ffd4ca62ac7cbac69bdb848946f23561d1b6d',
      '2a71fce897f75f3c84cec53f4f58d9cf8353367968f2d2af4f9eb6b7e45befe5',
    ),
    '1.5.0': (
      '135f611ea94876cf29abe8d6bfb95532dc69979bdea8e67ee5bcdce9e1306fc6',
      '054aa10eb3deaf27b223d14c8d4931e679e6827b8b10109e9c0dd4b7b09af6fd',
    ),
  },
  Item.shadow: {
    '0.5.2': (
      '11ce2db87ac3b0500af877117cbf65ab7119f4899c5a84655e16fbb5aeb45869',
      'fc322376845cd9cd9d7bab4386768c4c27fdc43e3bc14ea0fa6da1418224d182',
    ),
    '0.5.1': (
      '0bb7b03fed2c16a5378e7d8e493d207d121a553558a94fffed320825d41495ee',
      '8fcc7fa4f7178d2499c8233f847d7440a95a5b277ce284845582a6bbac151bc1',
    ),
    '0.5.0': (
      '25fcbe83617de65208e51be768e6505b48795c975a323cc2457973605e43794e',
      '37e9287c6c24de71a879b8900df9e0084be50cfd89160bcb173c48e2182a7b5b',
    ),
  },
};

FileSystemEntityType _type(String path) =>
    FileSystemEntity.typeSync(path, followLinks: false);

class WindowsCatalogBehind implements Exception {
  const WindowsCatalogBehind();
}

class WindowsGames extends ChangeNotifier {
  WindowsGames(
    this.library, {
    Directory? profile,
    Future<void> Function(Directory)? explorer,
    int Function(Directory)? freeBytes,
    bool Function(File)? idle,
  }) : _profile = profile,
       _explorer = explorer ?? openWindowsFolder,
       _free = freeBytes ?? windowsFreeBytes,
       _idle = idle ?? windowsExecutableIdle;
  final Future<void> Function(Directory) _explorer;
  final int Function(Directory) _free;
  final bool Function(File) _idle;
  late final _locations = _WindowsLocations(this);
  bool _moving = false, _moveCancelled = false;
  bool get supportsManagedRemoval => Platform.isWindows;
  bool cleanupDeferred = false;
  bool keepPrevious(Item item) =>
      library.preferences.getBool('windows.keepPrevious.${item.name}') ?? false;
  Future<bool> setKeepPrevious(Item item, bool keep) =>
      library.preferences.setBool('windows.keepPrevious.${item.name}', keep);
  Future<void> uninstallManaged(Item item, String expected) =>
      _locations.locked(() async {
        if (busy || library.updates?.busy == true) throw _inUse;
        WindowsSnapshot.clear(library);
        await _WindowsCleanup(this, item).recover();
        await _Retention(this, item).uninstall(expected);
        WindowsSnapshot.clear(library);
        library.changed();
      });
  String get defaultLocation => _locations.defaultLocation;
  Future<String?> pickLocation() async => (await pickWindowsFolder())?.path;
  Future<void> setDefaultLocation(String? path) => _locations.setDefault(path);
  String location(Item item, String version) => _release(item, version).path;
  Future<String> moveInstallation(
    Item item,
    String path,
    String expectedVersion,
  ) => _locations
      .move(item, path, expectedVersion)
      .whenComplete(() => WindowsSnapshot.clear(library));
  Future<void> openFolder(Item item) => _locations.locked(() async {
    final version = await installed(item);
    require(version != null && !_disposed);
    final dir = _release(item, version!);
    checkWindowsFolder(dir);
    await _explorer(dir);
  });
  final Library library;
  final Directory? _profile;
  LinuxDownload? _transfer;
  bool _disposed = false;
  bool _installing = false, _cancelInstall = false;
  bool get busy => _moving || _installing || _transfer != null;
  String status = '';
  double? _progress;
  double? get progress => _progress;
  File? _verifiedExecutable;
  File? get verifiedExecutable => _verifiedExecutable;

  // A queue may veto a transfer after disk inspection and before commit.
  // This never grants permission or replaces the catalog/file checks.
  bool Function(String? installed, File? executable)? updateGuard;

  void _show(String value, {double? progress}) {
    status = value;
    _progress = progress;
    if (!_disposed) notifyListeners();
  }

  void cancel() {
    _moveCancelled = true;
    _cancelInstall = true;
    _transfer?.cancel();
  }

  @override
  void dispose() {
    _disposed = true;
    cancel();
    super.dispose();
  }

  Directory get _base {
    final local = Platform.environment['LOCALAPPDATA'] ?? '';
    require(
      _profile != null ||
          (Abi.current() == Abi.windowsX64 &&
              RegExp(r'^[A-Za-z]:\\').hasMatch(local)),
    );
    final parent = _profile ?? Directory(local);
    require(
      parent.isAbsolute && _type(parent.path) == FileSystemEntityType.directory,
    );
    checkWindowsFolder(parent);
    final dir = Directory(_under(parent.path, 'CoreManagedGames'));
    checkWindowsPath(dir.path, allowMissing: true);
    if (_type(dir.path) == FileSystemEntityType.notFound) dir.createSync();
    require(_type(dir.path) == FileSystemEntityType.directory);
    return dir;
  }

  Map<String, (String, String)> _versions(Item item) => {
    if (item == Item.shadow && library.gameCatalog == null)
      for (final row in GameFeed.shadowWindows.reversed)
        row.version: (row.digest.substring(7), row.pack.substring(7)),
    for (final entry
        in (library.gameFeedFor(_id(item) ?? '')?.current.windowsInstallers ??
                [])
            .reversed)
      if (entry.game == _id(item))
        entry.version: (entry.digest.substring(7), entry.pack.substring(7)),
    for (final a in _apps(item).toList().reversed)
      a.release.version: (a.release.digest.substring(7), ''),
    if (item == Item.odd) _oddDev: _oddDevHashes,
    ...?_builds[item],
  };
  static String? _id(Item item) => switch (item) {
    Item.pocket => 'pocket-parade',
    Item.gram => 'gram',
    Item.trans => 'trans',
    Item.typesync => 'typesync',
    Item.majika => 'majika',
    Item.unai => 'unai',
    _ => sharedProjects[item],
  };
  Iterable<WindowsPackage> _apps(Item item) =>
      (library.windowsCatalog?.current.installers ?? const <WindowsPackage>[])
          .where((a) => a.release.policy.project == _id(item));
  WindowsPackage? _package(Item item, String version) =>
      _apps(item).where((a) => a.release.version == version).firstOrNull;
  LinuxBuild? localOffer(Project p, bool dev) {
    final item = localItem(p);
    if (item == Item.gram) {
      final feed = library.gramGames?.current;
      if (feed != null) {
        if (!dev || p.repository != 'khonager/gram') return null;
        final native = feed.windows.last;
        return LinuxBuild(
          version: native.version,
          dev: true,
          digest: native.digest,
          size: native.size,
          assetId: native.id,
          publicDownload: native.url,
          sha: feed.entries['gram']!.release.json['target_commitish'],
        );
      }
      return dev && library.github.connected
          ? LinuxBuild.gram(
              p,
              library.states[p.id]?.releases ?? const [],
              windows: true,
            )
          : null;
    }
    final app = item == null
        ? null
        : library.windowsCatalog?.current.offer(p.id, dev);
    if (app != null) {
      if (p.repository != app.policy.repo) return null;
      return LinuxBuild(
        version: app.version,
        dev: app.development,
        digest: app.digest,
        sha: app.source,
        size: app.size,
        assetId: app.id,
        publicDownload: app.url,
      );
    }
    final embedded = offer(p, dev);
    if (!dev || (item != Item.glowferry && embedded == null)) return embedded;
    if (item == Item.glowferry && p.repository != 'khonager/core') return null;
    if (item == Item.shadow) {
      final spec = p.gameDelivery?['windowsX64'];
      if (!library.device.windowsX64 ||
          library.device.android ||
          spec?['id'] != 954609164 ||
          spec?['size'] != 43610177 ||
          spec?['sha'] != '4e9de1fc4da13efcf4811f860e6f2954c25601b4') {
        return null;
      }
    }
    final fresh =
        (item == Item.glowferry ? library.extraGames : library.gameCatalog)
            ?.current
            .windowsInstallers
            .where((w) => w.game == p.id)
            .lastOrNull;
    if (fresh == null) return embedded;
    return LinuxBuild(
      version: fresh.version,
      sha: item == Item.shadow ? _shadowSources[fresh.version] : null,
      dev: true,
      digest: fresh.digest,
      size: fresh.size,
      assetId: fresh.id,
      publicDownload: fresh.url,
    );
  }

  Directory _release(Item item, String version) {
    require(_versions(item).containsKey(version));
    return Directory(
      _under(_locations.root(item).path, '${_titles[item]}-$version'),
    );
  }

  static Item? localItem(Project p) =>
      _titles.keys.where((i) => _id(i) == p.id).firstOrNull;
  static LinuxBuild? offer(Project p, bool dev) {
    final item = localItem(p);
    if (item == Item.odd && dev) {
      if (p.repository != 'khonager/core' || offer(p, false) == null) {
        return null;
      }
      return LinuxBuild(
        version: _oddDev,
        dev: true,
        digest: 'sha256:${_oddDevHashes.$1}',
        sha: '78d5753e0523ad93d5e36a8348328c41436e5bd0',
        size: 44877982,
        assetId: 968985720,
        publicDownload: Uri.parse(
          'https://github.com/khonager/core/releases/download/odd-shift-$_oddDev/OddShift-$_oddDev-Windows-x86_64.zip',
        ),
      );
    }
    if (item == null ||
        item == Item.gram ||
        !_builds.containsKey(item) ||
        dev != (item != Item.odd)) {
      return null;
    }
    final version = _builds[item]!.keys.first;
    final digest = 'sha256:${_builds[item]![version]!.$1}';
    if (item == Item.tipstroke) {
      if (p.repository != 'khonager/TipStroke' ||
          p.windowsAsset !=
              'windows-v0.1.3-dev.220572505/TipStroke-Windows-x64.zip') {
        return null;
      }
      return LinuxBuild(
        version: version,
        dev: dev,
        size: 30689809,
        assetId: 954868876,
        digest: digest,
        publicDownload: Uri.parse(p.windowsDownload!),
      );
    }
    if (item == Item.currents) {
      final pin = p.gameDelivery?['windowsX64'];
      if (p.repository != 'khonager/Riverfold' ||
          p.linuxX64?['private'] != true ||
          pin?['tag'] != 'native-v0.1.0' ||
          pin?['id'] != 945215625 ||
          pin?['size'] != 38304013 ||
          pin?['digest'] != digest ||
          pin?['name'] != 'RiverfoldCurrents-0.1.0-Windows-x86_64.zip') {
        return null;
      }
      return LinuxBuild(
        version: version,
        dev: true,
        digest: digest,
        size: 38304013,
        assetId: 945215625,
      );
    }
    if (p.repository != 'khonager/core') return null;
    if (item == Item.elemental) {
      return LinuxBuild(
        version: version,
        dev: true,
        size: 296802431,
        assetId: 954628580,
        digest: digest,
        publicDownload: Uri.parse(
          'https://github.com/khonager/core/releases/download/elemental-0.31.0-dev.1/Elemental-Crossing-v0.31-Windows.zip',
        ),
      );
    }
    final spec = p.gameDelivery?['windowsX64'];
    final name = '${_titles[item]}-$version-Windows-x86_64.zip';
    final tag = item == Item.pocket
        ? '${p.id}-$version-windows'
        : '${p.id}-$version';
    if (item == Item.pocket &&
        (spec is! Map ||
            spec['version'] != '$version-windows' ||
            spec['sha'] != 'cc88651f8c7adee8d821f18644bdffc2b6ab0e00' ||
            spec['id'] != 955973474 ||
            spec['size'] != 37830121)) {
      return null;
    }
    if (spec == null ||
        spec['name'] != name ||
        spec['tag'] != tag ||
        spec['digest'] != digest ||
        spec['size'] is! int ||
        spec['size'] <= 0 ||
        spec['size'] > 128 * 1024 * 1024 ||
        spec['id'] is! int ||
        spec['id'] <= 0) {
      return null;
    }
    return LinuxBuild(
      version: version,
      dev: dev,
      size: spec['size'],
      assetId: spec['id'],
      digest: digest,
      publicDownload: Uri.parse('${p.githubUrl}/releases/download/$tag/$name'),
    );
  }

  // A promoted release with an identical verified archive needs no new copy.
  bool isUpgrade(Item item, String installed, LinuxBuild candidate) =>
      (compareAvailableVersion(installed, candidate.version) ?? 0) > 0 &&
      (item != Item.tipstroke ||
          _package(item, installed)?.release.digest != candidate.digest);

  Future<void> installLocal(Project p, {LinuxBuild? approved}) async {
    require(
      library.device.windows &&
          !library.device.android &&
          (_profile != null || library.device.windowsX64) &&
          !busy &&
          !_disposed,
    );
    final item = localItem(p)!;
    // Resolve the transfer locally. A displayed build can only veto it.
    final build = localOffer(p, library.prefersDevelopment(p))!;
    require(
      approved == null || (approved.dev == build.dev && _current(p, approved)),
    );
    bool current() =>
        library.prefersDevelopment(p) == build.dev &&
        _current(p, build) &&
        (item != Item.currents || library.github.connected);
    // The button may still show the previous frame during an async refresh.
    require(current());
    final old = await installed(item);
    require(
      !busy &&
          !_disposed &&
          current() &&
          (updateGuard?.call(old, _verifiedExecutable) ?? true) &&
          (old == null || isUpgrade(item, old, build)),
    );
    await _install(p, item, build, old, local: true);
  }

  Future<void> launchLocal(Project p, String version) =>
      _locations.locked(() async {
        require(library.device.windowsX64 && !library.device.android);
        final item = localItem(p)!;
        require(await installed(item) == version);
        final exe = _verifiedExecutable!;
        require(
          Platform.isWindows && library.device.windows && !_disposed && !busy,
        );
        await Process.start(
          exe.path,
          const [],
          workingDirectory: exe.parent.path,
          mode: ProcessStartMode.detached,
        );
      });

  String _folder(Item item, String version) => item == Item.elemental
      ? 'Elemental-Crossing-v${version.endsWith(".0") ? version.substring(0, version.length - 2) : version}-Windows'
      : '${_titles[item]}-Windows';

  static Set<String> tipPaths(String version) =>
      _tipInventory(version).keys.toSet();

  Future<File> _tip(Directory dir, String version) async {
    require(_type(dir.path) == FileSystemEntityType.directory);
    final files = {..._tipInventory(version)};
    Future<void> check(Directory current, String prefix) async {
      for (final entity in current.listSync(followLinks: false)) {
        final path =
            prefix + entity.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
        if (entity is Directory) {
          require(files.keys.any((f) => f.startsWith('$path/')));
          await check(entity, '$path/');
        } else {
          require(
            entity is File &&
                files.remove(path) ==
                    (await sha256.bind(entity.openRead()).single).toString(),
          );
        }
      }
    }

    await check(dir, '');
    require(files.isEmpty);
    return File('${dir.path}/tipstroke.exe');
  }

  // Retain the exact private release as the offline source of file hashes.
  // No unauthenticated local receipt can authorize another executable.
  Future<File> _verifyPrivate(
    Directory release,
    Item item,
    String version,
  ) async {
    final title = _titles[item]!;
    final folder = '$title-Windows';
    final archive = File('${release.path}/package.zip');
    final gram = item == Item.gram
        ? library.gramGames?.current.windows
              .where((w) => w.version == version)
              .firstOrNull
        : null;
    final directory = Directory('${release.path}/$folder');
    require(
      _type(release.path) == FileSystemEntityType.directory &&
          _type(archive.path) == FileSystemEntityType.file &&
          _type(directory.path) == FileSystemEntityType.directory,
    );
    final scratch = await _base.createTemp('.verify-');
    try {
      final hashes = await extractGame(
        archive: archive,
        target: scratch,
        files: {'$folder/$title.exe', '$folder/$title.pck'},
        size: gram?.size ?? (item == Item.gram ? 42113014 : 38304013),
        digest: gram?.digest ?? 'sha256:${_builds[item]![version]!.$1}',
        cancelled: () => _disposed || _transfer?.cancelled == true,
      );
      if (gram != null) {
        require(
          hashes['$folder/$title.pck'] == gram.pack &&
              hashes['$folder/$title.exe'] == 'sha256:$_runner' &&
              hashes.keys.toSet().difference({
                '$folder/$title.pck',
                '$folder/$title.exe',
                '$folder/Godot-License.txt',
                '$folder/Godot-Notices.txt',
              }).isEmpty &&
              hashes.length == 4,
        );
      }
      final exe = File('${directory.path}/$title.exe');
      for (final file in directory.listSync(followLinks: false)) {
        require(
          file is File &&
              hashes.remove('$folder/${file.uri.pathSegments.last}') ==
                  'sha256:${await sha256.bind(file.openRead()).single}',
        );
      }
      require(hashes.isEmpty);
      return exe;
    } finally {
      await scratch.delete(recursive: true);
    }
  }

  Future<File> _verify(Directory release, Item item, String version) async {
    checkWindowsFolder(release);
    // Junctions are directories to dart:io on some Windows versions. Check
    // each component before descending, including inside Flutter packages.
    void validate(Directory dir) {
      for (final entry in dir.listSync(followLinks: false)) {
        checkWindowsPath(entry.path);
        if (entry is Directory) {
          validate(entry);
        } else {
          require(entry is File);
        }
      }
    }

    validate(release);
    final title = _titles[item]!;
    final bundle = _package(item, version);
    if (bundle != null) return bundle.release.verify(release, bundle.index);
    if (item != Item.tipstroke) {
      final allowed = {
        _folder(item, version),
        if (item == Item.currents || item == Item.gram) 'package.zip',
      };
      for (final e in release.listSync(followLinks: false)) {
        require(allowed.remove(_leaf(e)));
      }
      require(allowed.isEmpty);
    }
    if (item == Item.currents || item == Item.gram) {
      return _verifyPrivate(release, item, version);
    }
    if (item == Item.tipstroke) return _tip(release, version);
    final folder = Directory('${release.path}/${_folder(item, version)}');
    require(
      _type(release.path) == FileSystemEntityType.directory &&
          _type(folder.path) == FileSystemEntityType.directory,
    );
    if (item == Item.shadow && _shadowInventories.containsKey(version)) {
      return _verifyShadow(folder, version);
    }
    final allowed = {
      '$title.exe',
      '$title.pck',
      if (item == Item.elemental) ...[
        'LICENSE',
        'ELEMENTAL-LAB.md',
        'BOSS-DESIGN-NOTES.md',
        'TRAVELER-CREDITS.txt',
        'Asset Credits.txt',
        'Audio-Credits.txt',
      ] else ...[
        'Godot-License.txt',
        'Godot-Notices.txt',
        if (item == Item.glowferry) ...[
          'ANDROID.md',
          'LOCATION.md',
          'NEIGHBORHOODS.md',
          'PRIVACY.md',
          'README.md',
          'OFL-Barlow.txt',
          'OFL-Montserrat.txt',
          'Ring.txt',
          'Ring.json',
          'Lime-Quay.json',
        ] else if (item == Item.pocket) ...[
          'Apache-2.0.txt',
          'OpenSans-license.txt',
        ] else if (item == Item.odd) ...[
          if (version == _oddDev) 'README.md',
          'OFL-Barlow.txt',
          'OFL-Montserrat.txt',
        ] else ...[
          'Barlow-OFL.txt',
          'Inter-OFL.txt',
          if (version != '0.5.0') ...[
            'COMBOS.md',
            'AUDIO.md',
            'MOVES.md',
            'README.md',
            if (item != Item.shadow || version != '0.5.7') 'APPLE.md',
            'LAN.md',
            if (item != Item.shadow || version != '0.5.7') 'ANDROID.md',
          ],
        ],
      ],
    };
    for (final entry in folder.listSync(followLinks: false)) {
      require(entry is File && allowed.remove(entry.uri.pathSegments.last));
    }
    require(allowed.isEmpty);
    if (item == Item.odd && version == _oddDev) {
      for (final doc in _oddDevDocs.entries) {
        final f = File('${folder.path}/${doc.key}');
        require(
          await f.length() <= 128 * 1024 &&
              (await sha256.bind(f.openRead()).single).toString() == doc.value,
        );
      }
    }
    final exe = File('${folder.path}/$title.exe');
    final pack = File('${folder.path}/$title.pck');
    require(
      await exe.length() == 104544768 &&
          await pack.length() <
              (item == Item.elemental ? 400 : 32) * 1024 * 1024,
    );
    require(
      (await sha256.bind(exe.openRead()).single).toString() == _runner &&
          (await sha256.bind(pack.openRead()).single).toString() ==
              _versions(item)[version]!.$2,
    );
    return exe;
  }

  @visibleForTesting
  void Function(String)? interruption;
  Future<String?> installed(Item item) async {
    if (Platform.isWindows) {
      final txn = _WindowsCleanup(this, item);
      if (txn.pending) {
        if (Zone.current[_locations] == true) {
          await txn.recover();
        } else {
          await _locations.locked(txn.recover);
        }
      }
    }
    return _verifiedVersion(item);
  }

  Future<String?> _verifiedVersion(Item item) async {
    _verifiedExecutable = null;
    final known = _versions(item);
    require(known.isNotEmpty);
    // If a newer Core or catalog placed a release here, an older snapshot
    // cannot treat it as absent. A name may veto, never authorize, a build.
    final prefix = '${_titles[item]}-'.toLowerCase();
    final managed = RegExp(r'^\d+\.\d+\.\d+(?:-(?:dev|preview)\.\d+)?$');
    for (final entry in _locations.root(item).listSync(followLinks: false)) {
      if (entry is File) continue;
      final name = entry.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
      if (!name.toLowerCase().startsWith(prefix)) continue;
      final version = name.substring(prefix.length);
      if (managed.hasMatch(version) &&
          (compareAvailableVersion(known.keys.first, version) ?? 0) > 0) {
        throw const WindowsCatalogBehind();
      }
    }
    for (final version in known.keys) {
      final dir = _release(item, version);
      if (_type(dir.path) == FileSystemEntityType.notFound) continue;
      _verifiedExecutable = await _verify(dir, item, version);
      return version;
    }
    return null;
  }

  // A catalog refresh can replace metadata during approval or transfer.
  bool _current(Project project, LinuxBuild approved) {
    final live = localOffer(project, approved.dev);
    return live != null &&
        live.version == approved.version &&
        live.dev == approved.dev &&
        live.assetId == approved.assetId &&
        live.sha == approved.sha &&
        live.size == approved.size &&
        live.digest == approved.digest &&
        live.publicDownload == approved.publicDownload;
  }

  Future<void> _install(
    Project project,
    Item item,
    LinuxBuild build,
    String? previous, {
    bool local = false,
  }) async {
    require(!busy && !_disposed);
    _installing = true;
    _cancelInstall = false;
    try {
      await _locations.locked(() async {
        _show('Checking installation…', progress: 0);
        require(await installed(item) == previous);
        if (_disposed || _cancelInstall) {
          _show('Transfer cancelled.');
          return;
        }
        if (previous != null &&
            Platform.isWindows &&
            !_idle(_verifiedExecutable!)) {
          throw _closeFirst;
        }
        final prior = _locations.root(item);
        final dest = _locations.installRoot(item, previous);
        await _installInto(project, item, build, previous, prior, dest, local);
      });
    } on WindowsMoveFailure catch (e) {
      _show(e.message);
    } catch (_) {
      _show(
        'Installation changed or is unavailable. Check the folder and retry.',
      );
    } finally {
      _installing = false;
      _show(status);
    }
  }

  Future<void> _installInto(
    Project project,
    Item item,
    LinuxBuild build,
    String? previous,
    Directory prior,
    Directory dest,
    bool local,
  ) async {
    final bundle = _package(item, build.version);
    final transfer = _transfer = LinuxDownload(
      item == Item.currents ||
              (item == Item.gram && build.publicDownload == null)
          ? library.github
          : library.publicGitHub,
      dest,
      app: bundle?.release,
    );
    try {
      _show('Downloading ${project.name}…', progress: 0);
      final archive = await transfer.fetch(
        project,
        build,
        (bytes) => _show(
          'Downloading ${project.name} · ${bytes * 100 ~/ build.size}%',
          progress: bytes / build.size,
        ),
      );
      require(!transfer.cancelled);
      _show('Verifying ${project.name}…');
      final stage = await dest.createTemp('.stage-');
      try {
        final title = _titles[item]!;
        if (bundle != null) {
          await bundle.release.stage(
            archive,
            stage,
            bundle.index,
            () => transfer.cancelled,
          );
        } else {
          await extractGame(
            archive: archive,
            target: stage,
            files: item == Item.tipstroke
                ? tipPaths(build.version)
                : item == Item.shadow &&
                      _shadowInventories.containsKey(build.version)
                ? _shadowInventories[build.version]!.keys.toSet()
                : {
                    '${_folder(item, build.version)}/$title.exe',
                    '${_folder(item, build.version)}/$title.pck',
                    if (item == Item.glowferry) ...[
                      'Glowferry-Windows/Ring.json',
                      'Glowferry-Windows/Lime-Quay.json',
                    ],
                    if (item == Item.elemental)
                      '${_folder(item, build.version)}/LICENSE',
                  },
            size: build.size,
            digest: build.digest,
            cancelled: () => transfer.cancelled,
          );
          if (item == Item.currents || item == Item.gram) {
            await archive.copy('${stage.path}/package.zip');
          }
        }
        await _verify(stage, item, build.version);
        require(await installed(item) == previous);
        if (previous != null &&
            Platform.isWindows &&
            !_idle(_verifiedExecutable!)) {
          throw _closeFirst;
        }
        final finalDir = Directory(
          _under(dest.path, '${_titles[item]}-${build.version}'),
        );
        checkWindowsPath(finalDir.path, allowMissing: true);
        require(
          !transfer.cancelled &&
              !_disposed &&
              library.prefersDevelopment(project) == build.dev &&
              _current(project, build) &&
              (updateGuard?.call(previous, _verifiedExecutable) ?? true) &&
              _type(finalDir.path) == FileSystemEntityType.notFound,
        );
        cleanupDeferred = false;
        String? seal;
        if (Platform.isWindows) {
          try {
            seal = _ReleaseTree(stage).scan();
          } catch (_) {
            cleanupDeferred = true;
          }
        }
        if (Platform.isWindows && seal != null) {
          _WindowsCleanup(this, item).activation(dest, build.version, seal);
        }
        stage.renameSync(finalDir.path);
        interruption?.call('installed');
        _locations.activate(item, prior, dest);
        WindowsSnapshot.clear(library);
        if (Platform.isWindows && seal != null) {
          await _WindowsCleanup(this, item).recover();
        }
        await _Retention(this, item).register(build.version, previous, seal);
        _show(
          local
              ? 'Installed ${build.version}.'
              : '${project.name} ${build.version} installed. Choose Receive once to allow a launch.',
        );
        try {
          await archive.delete();
        } on FileSystemException {
          /* Verified cache can remain. */
        }
      } finally {
        if (_type(stage.path) == FileSystemEntityType.directory) {
          await stage.delete(recursive: true);
        }
      }
    } on WindowsMoveFailure catch (e) {
      _show(e.message);
    } catch (_) {
      _show(
        transfer.cancelled
            ? 'Transfer cancelled.'
            : 'Could not verify or install this release. Previous files kept.',
      );
    } finally {
      _transfer = null;
      _show(status);
    }
  }

  Future<Target> target(Item item, Confirm approve) async {
    require(
      !busy &&
          windowsTitles.containsKey(item) &&
          library.device.windows &&
          (_profile != null || library.device.windowsX64) &&
          !library.device.android,
    );
    final project = library.projects.singleWhere(
      (p) => p.id == sharedProjects[item],
    );
    final dev = library.prefersDevelopment(project);
    final version = _builds[item]!.keys.first;
    final digest = 'sha256:${_builds[item]![version]!.$1}';
    final spec = project.gameDelivery!['windowsX64'];
    final current = localOffer(project, dev);
    require(current != null);
    final offered = current!.version;
    final binding =
        '${project.id}/$dev/$offered/${current.digest}/${current.size}/${current.assetId}';
    require(
      project.repository == 'khonager/core' &&
          dev == project.distributionDev &&
          spec['tag'] == '${project.id}-$version' &&
          spec['digest'] == digest &&
          spec['name'] == '${_titles[item]}-$version-Windows-x86_64.zip',
    );
    // Installed titles remain available offline. An install or update also
    // needs the matching live GitHub release, asset ID, size and URL.
    LinuxBuild? build;
    if (offered != version) {
      build = current;
    } else if (await installed(item) != version) {
      final releases = await library.publicGitHub.releases(
        project,
        revalidate: true,
      );
      final route = GameDelivery.resolve(
        project,
        releases,
        TargetPlatform.windows,
        dev,
      );
      require(route != null && spec['size'] <= 128 * 1024 * 1024);
      build = LinuxBuild(
        version: version,
        dev: dev,
        digest: digest,
        size: spec['size'],
        assetId: spec['id'],
        publicDownload: Uri.parse(route!.url),
      );
    }
    bool ready() =>
        !busy &&
        !_disposed &&
        library.prefersDevelopment(project) == dev &&
        _current(project, current) &&
        (build == null || _current(project, build));
    Future<Snapshot> inspect(Item i) async {
      require(i == item && ready());
      final old = await installed(i);
      require(ready());
      final upgrade =
          build != null &&
          (old == null || (compareAvailableVersion(old, offered) ?? 0) > 0);
      return Snapshot(
        '$binding/$old',
        installed: old,
        upgrade: upgrade ? offered : null,
        launchable: old != null,
      );
    }

    return Target(
      System.windows,
      {item: Permission.values.toSet()},
      inspect,
      (action, i, before, valid) async {
        require(
          i == item &&
              ready() &&
              before.binding == '$binding/${before.installed}',
        );
        if (action == Permission.launch) {
          final v = before.installed!;
          await _locations.locked(() async {
            require(await installed(item) == v);
            final file = _verifiedExecutable!;
            require(await valid() && ready() && Platform.isWindows);
            await Process.start(
              file.path,
              const [],
              workingDirectory: file.parent.path,
              mode: ProcessStartMode.detached,
            );
          });
          return Receipt.launchRequested;
        }
        require(
          build != null &&
              before.upgrade == offered &&
              action ==
                  (before.installed == null
                      ? Permission.install
                      : Permission.update) &&
              await valid() &&
              ready(),
        );
        unawaited(_install(project, item, build!, before.installed));
        return Receipt.queued;
      },
      approve,
      development: dev,
    );
  }
}
