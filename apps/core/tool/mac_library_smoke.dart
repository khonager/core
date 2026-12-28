// CI target only. Build separately, after packaging the normal lib/main.dart.
import 'dart:io';

import 'package:core_app/data/game_catalog.dart';
import 'package:core_app/data/mac_manager.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

void require(bool ok, String rule) {
  if (!ok) throw StateError(rule);
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SizedBox.shrink());
  try {
    final phase = Platform.environment['CORE_LIBRARY_CHECK'];
    require(
      Platform.isMacOS &&
          Platform.environment['GITHUB_ACTIONS'] == 'true' &&
          (phase == 'install' || phase == 'restore'),
      'CI launch required',
    );
    final prefs = await SharedPreferences.getInstance();
    final client = http.Client();
    final catalog = MacCatalog(
      prefs,
      client,
      await rootBundle.loadString('assets/macos-v1.json'),
    );
    final manager = MacManager(catalog)..start();
    await manager.ready;
    if (phase == 'install') {
      require(!manager.authorized, 'Expected a fresh runner');
      require(
        await manager.useCoreStorage(),
        manager.error('access') ?? 'Select private library',
      );
    }
    require(
      manager.authorized &&
          manager.folderLabel == 'Core storage' &&
          !manager.sessionOnly,
      manager.error('access') ?? 'Restore private library',
    );
    final row = manager.release('tipstroke', true)!;
    require(row.build == 220582539, 'Catalog changed');
    if (phase == 'install') {
      require(
        manager.installed('tipstroke') == null,
        'Unexpected existing app',
      );
      await manager.install(row);
    }
    await manager.inspect();
    require(
      manager.installed(row.id)?.build == row.build,
      manager.error(row.id) ??
          manager.error('access') ??
          'Missing installed app',
    );
    stdout.writeln(
      'Core sandbox $phase verified TipStroke build ${row.build} and managed receipt.',
    );
    manager.dispose();
    client.close();
    await stdout.flush();
    exit(0);
  } catch (error, stack) {
    stderr.writeln('Core sandbox test failed: $error');
    stderr.writeln(stack);
    await stderr.flush();
    exit(1);
  }
}
