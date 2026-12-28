import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'data/game_catalog.dart';
import 'data/mac_manager.dart';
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
  MacManager? mac;
  if (device.macSupported) {
    final seed = await rootBundle.loadString('assets/macos-v1.json');
    try {
      MacCatalog? additional;
      try {
        additional = MacCatalog.apps(
          preferences,
          github.client,
          await rootBundle.loadString('assets/macos-apps-v2.json'),
          cache: openCatalogCache(macApps: true, extra: true),
        );
      } catch (_) {
        // A damaged optional app feed cannot prevent games or self-updates.
      }
      mac = MacManager(
        MacCatalog(
          preferences,
          github.client,
          seed,
          cache: openCatalogCache(macApps: true),
        ),
        apps: additional,
      );
    } catch (_) {
      // A missing home directory must not prevent opening Core.
    }
  }
  final library = Library(
    mac: mac,
    windowsCatalog: windows,
    preferences: preferences,
    github: github,
    device: device,
    gameCatalog: catalog,
    extraGames: extra,
  );
  runApp(CoreApp(library: library));
  if (mac != null) {
    final manager = mac;
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => manager.confirmStartup(),
    );
  }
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
