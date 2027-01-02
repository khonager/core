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
  final device = Device();
  final github = GitHub();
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
        await rootBundle.loadString('assets/shadow-v23.json'),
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
  await library.init();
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
