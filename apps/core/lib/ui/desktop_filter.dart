import 'package:material_ui/material_ui.dart';

import '../domain/project.dart';
import '../data/library.dart';
import '../platform/device.dart';
import 'windows_install_stub.dart' if (dart.library.io) 'windows_install.dart';
import 'linux_install.dart';

enum CatalogGroup { all, games, apps, websites }

class DesktopFilter {
  DesktopFilter({this.library, this.linuxAvailable});
  final Library? library;
  final bool Function(Project)? linuxAvailable;
  Set<String> installedWindows = {};
  CatalogGroup group = CatalogGroup.all;
  bool supported = true;

  bool known(Device d) => !d.android && (d.windows || d.linux || d.mac);
  bool native(Project p, Device d, {bool deck = false}) {
    if (deck) return linuxAvailable?.call(p) == true || hasNixInstall(p);
    if (d.mac) {
      return d.macSupported &&
          (p.id == 'core' || library?.mac?.available(p.id) == true);
    }
    if (d.windows) {
      return d.windowsX64 &&
          (installedWindows.contains(p.id) ||
              windowsBuildAvailable(library, p.windowsReleaseProject));
    }
    return d.linux && hasNixInstall(p);
  }

  bool accepts(Project p, Device d, {bool deck = false}) {
    final here = native(p, d, deck: deck);
    final web = p.safeWebsite != null;
    final game = p.category == 'Games' || p.linuxX64?['schema'] == 1;
    final scoped = supported && (deck || known(d));
    if (scoped && !here && !web) return false;
    return switch (group) {
      CatalogGroup.all => true,
      CatalogGroup.websites => web,
      CatalogGroup.games => game && (!scoped || here),
      CatalogGroup.apps =>
        !game &&
            (scoped
                ? here
                : p.packageId != null || p.windowsAsset != null || here),
    };
  }

  String label(Project p, Device d, {bool deck = false}) {
    if (native(p, d, deck: deck)) {
      if (d.mac && !deck) return 'macOS';
      return deck || !d.windows ? 'Linux' : 'Windows';
    }
    if (p.safeWebsite != null) return 'Website';
    final windows = windowsBuildAvailable(library, p.windowsReleaseProject);
    return [
      if (windows) 'Windows',
      if (p.linuxX64 != null) 'Linux',
      if (p.packageId != null) 'Android',
      if (p.linuxX64 == null && p.packageId == null && !windows)
        'No compatible build confirmed',
    ].join(' · ');
  }
}

class CatalogFilters extends StatelessWidget {
  const CatalogFilters(
    this.filter,
    this.changed, {
    required this.known,
    super.key,
  });
  final DesktopFilter filter;
  final VoidCallback changed;
  final bool known;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Wrap(
        spacing: 5,
        runSpacing: 3,
        children: [
          for (final g in CatalogGroup.values)
            ChoiceChip(
              label: Text(switch (g) {
                CatalogGroup.all => 'All',
                CatalogGroup.games => 'Games',
                CatalogGroup.apps => 'Apps',
                CatalogGroup.websites => 'Websites',
              }),
              showCheckmark: false,
              selected: filter.group == g,
              onSelected: (_) {
                filter.group = g;
                changed();
              },
            ),
        ],
      ),
      if (known)
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Supported on this device'),
          value: filter.supported,
          onChanged: (v) {
            filter.supported = v;
            changed();
          },
        ),
    ],
  );
}
