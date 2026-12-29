import 'package:flutter/widgets.dart';
import '../domain/project.dart';
import '../data/library.dart';

bool managedWindows(Project p) => false;

class WindowsInstall extends SizedBox {
  const WindowsInstall({
    super.key,
    required Project project,
    required Library library,
    required bool dev,
  });
}

bool windowsBuildAvailable(Library? library, Project p) => false;
Future<Set<String>> offlineWindowsTitles(Library library) async => {};

Future<void> showInstallationFolders(
  BuildContext context,
  Library library,
) async {}
