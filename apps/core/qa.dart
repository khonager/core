import 'package:flutter/gestures.dart';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'domain/project.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'data/game_catalog.dart';
import 'data/github.dart';
import 'data/library.dart';
import 'platform/device.dart';
import 'platform/catalog_cache.dart'
    if (dart.library.io) 'platform/catalog_cache_io.dart';
import 'ui/build_activity.dart';
import 'ui/home.dart' if (dart.library.io) 'ui/linux_home.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  installBuildActivityFallback();
  final preferences = await SharedPreferences.getInstance();
  final device = Probe();
  final github = GitHub(client: MockClient((r) async {
print("PROBE query ${r.url.path}");
return http.Response(jsonEncode(r.url.path.endsWith('/releases')?[release(app).json]:[]),200);
}));
  GameCatalog? catalog;
  if (device.linux || device.windowsX64) {
    try {
      catalog = GameCatalog(
        preferences,
        github.client,
        await rootBundle.loadString('assets/games-v1.json'),
        cache: openCatalogCache(),
      );
    } catch (_) {
      // The installed project catalog can still open without the optional feed.
    }
  }
  GameCatalog? extra;
  if (device.linux || device.windowsX64) {
    try {
      extra = GameCatalog.extra(
        preferences,
        github.client,
        await rootBundle.loadString('assets/extra-v1.json'),
        cache: openCatalogCache(extra: true),
      );
    } catch (_) {
      /* Other catalogs remain usable. */
    }
  }
  // This channel requires a Linux installer that understands native plugins.
  // The shared feed remains compatible with clients that only retain the PCK.
  GameCatalog? shadow;
  if (device.linux) {
    try {
      shadow = GameCatalog.shadow(
        preferences,
        github.client,
        await rootBundle.loadString('assets/shadow-v3.json'),
        cache: openCatalogCache(shadow: true),
      );
    } catch (_) {
      // Older verified releases remain available on the shared feed.
    }
  }
  GameCatalog? gram;
  if (device.linux) {
    try {
      gram = GameCatalog.gram(
        preferences,
        github.client,
        await rootBundle.loadString('assets/gram-v1.json'),
        cache: openCatalogCache(gram: true),
      );
    } catch (_) {
      // Retain the authenticated legacy path if the isolated feed is absent.
    }
  }
  WindowsCatalog? windows;
  if (device.windowsX64) {
    try {
      windows = WindowsCatalog(
        preferences,
        github.client,
        await rootBundle.loadString('assets/windows-v1.json'),
        cache: openCatalogCache(windowsApps: true),
      );
    } catch (_) {
      /* No app feed. Keep legacy verified offers only. */
    }
  }
  final library = Library(
    windowsCatalog: windows,
    preferences: preferences,
    github: github,
    device: device,
    gameCatalog: catalog,
    extraGames: extra,
    gramGames: gram,
    shadowGames: shadow,
  );
  runApp(CoreApp(library: library));
  await preferences.setBool('release.development.sample',true);
await library.init();
library.states['sample']!.releases=[release(app)];
await preferences.setBool("autoUpdate.sample.dev",true);
await preferences.setBool("autoUpdate.pending.sample.dev",true);
await preferences.setString("autoUpdate.job.sample.dev","existing");
await library.pollDevice(statusOnly:true);
Future<void> page(String label)async{
await Future<void>.delayed(const Duration(seconds:3));
print('PROBE page $label');
await Future<void>.delayed(const Duration(seconds:6));
}
void tap(String label){
Offset? pos;
void visit(Element e){
final w=e.widget;
if(w is Text && w.data==label){
final box=e.findRenderObject() as RenderBox;
pos=box.localToGlobal(box.size.center(Offset.zero));
}
e.visitChildren(visit);
}
visit(WidgetsBinding.instance.rootElement!);
if(pos==null){print('PROBE missing $label');return;}
GestureBinding.instance.handlePointerEvent(PointerDownEvent(position:pos!));
GestureBinding.instance.handlePointerEvent(PointerUpEvent(position:pos!));
}
await page('Library'); tap('Updates');
await page('Updates'); tap('TipStroke');
await page('Detail'); device.offline=true;
await library.pollDevice(statusOnly:true);
await WidgetsBinding.instance.handlePopRoute();
await page('Back');
}

class CoreApp extends StatelessWidget {
  const CoreApp({super.key, required this.library});
  final Library library;
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Core',
    debugShowCheckedModeBanner: false,
    theme: coreTheme(),
    home: coreHome(library),
  );
}

const app = Project(
  id: 'sample',
  name: 'TipStroke',
  description: '',
  repository: 'owner/sample',
  packageId: 'dev.khonager.core.dev',
  devPackageId: 'sample.beta',
);
const core = Project(
  id: 'core',
  name: 'Core',
  description: '',
  repository: 'khonager/core',
  packageId: 'dev.khonager.core.dev',
);
final digest = 'sha256:${'a' * 64}';
final previous = 'sha256:${'b' * 64}';

Release release(
  Project project, {
  String version = '2.0.0-dev.1',
  bool dev = true,
  int id = 45,
  String name = 'Sample-universal.apk',
}) {
  final tag = dev ? 'dev' : 'v$version';
  return Release({
    'tag_name': tag,
    'html_url': '${project.githubUrl}/releases/tag/$tag',
    'published_at': '2026-12-10T12:00:00Z',
    'body': '',
    'name': '${project.name} $version',
    'prerelease': dev,
    'assets': [
      {
        'id': id,
        'name': name,
        'url':
            'https://api.github.com/repos/${project.repository}/releases/assets/$id',
        'browser_download_url':
            '${project.githubUrl}/releases/download/$tag/$name',
        'size': 46877997,
        'digest': digest,
      },
    ],
  });
}


class Probe extends Device {
 bool offline=false;
 @override
 Future<Map<String,dynamic>> status(String id,String? pkg)async{
 final row=await super.status(id,pkg);
 if(id=='sample.dev')row.addAll({'phase':'downloading','transferId':'existing','targetDigest':digest,'assetApi':release(app).apks.single['url'],'releaseTag':'dev','progress':offline ? 0.53 : 0.28,if(offline)'recovery':'offline'});
 return row;
 }
 @override
 Future<String?> download(String id,String name,String url,String? packageId,{String? releaseTag,Map<String,dynamic>? asset}) async {
 print("PROBE download $id $packageId");return 'qa-only';
 }
}