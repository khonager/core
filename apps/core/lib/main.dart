import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'data/github.dart';
import 'data/library.dart';
import 'platform/device.dart';
import 'ui/build_activity.dart';
import 'ui/home.dart' if (dart.library.io) 'ui/linux_home.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  installBuildActivityFallback();
  final preferences = await SharedPreferences.getInstance();
  final library = Library(
    preferences: preferences,
    github: GitHub(),
    device: Device(),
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
