import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import '../data/library.dart';
import '../domain/project.dart';
import 'theme.dart';

VoidCallback? appLauncher(
  BuildContext context,
  Library library,
  Project project, {
  bool dev = false,
}) {
  if (!library.device.android) return null;
  final packages = dev
      ? [project.devPackageId, project.packageId]
      : [project.packageId, project.devPackageId];
  final packageId = packages
      .whereType<String>()
      .where(library.installed.containsKey)
      .firstOrNull;
  if (packageId == null) return null;

  return () async {
    try {
      await library.device.launchApp(packageId);
    } catch (e) {
      if (!context.mounted) return;
      final reason = e is PlatformException
          ? e.message ?? 'Android could not open this app.'
          : 'This app could not be opened.';
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(reason)));
    }
  };
}

class ProjectIconButton extends StatelessWidget {
  const ProjectIconButton(
    this.project, {
    super.key,
    required this.onOpen,
    this.onDetails,
    this.size = 76,
  });
  final Project project;
  final VoidCallback? onOpen, onDetails;
  final double size;

  @override
  Widget build(BuildContext context) {
    final icon = ProjectIcon(project, size: size);
    final action = onOpen ?? onDetails;
    if (action == null) return icon;
    final label = onOpen == null
        ? 'View ${project.name} details'
        : 'Open ${project.name}';
    return Tooltip(
      message: label,
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: action,
          borderRadius: BorderRadius.circular(size * .27),
          splashFactory: InkRipple.splashFactory,
          child: icon,
        ),
      ),
    );
  }
}
