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
