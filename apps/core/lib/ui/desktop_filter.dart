import 'package:material_ui/material_ui.dart';
import '../domain/project.dart';
import '../platform/device.dart';
import 'windows_install_stub.dart' if (dart.library.io) 'windows_install.dart';
import 'linux_install.dart';

enum CatalogGroup { all, games, apps, websites }

class DesktopFilter {
  CatalogGroup group = CatalogGroup.all;
  bool supported = true;

  bool known(Device d) => !d.android && (d.windows || d.linux);
  bool native(Project p, Device d, {bool deck = false}) => deck
      ? (p.linuxX64?['schema'] == 1 || p.id == 'core' || hasNixInstall(p))
      : d.windows
      ? d.windowsX64 &&
            (p.id == 'core' || managedWindows(p.windowsReleaseProject))
      : d.linux && hasNixInstall(p);

  bool accepts(Project p, Device d, {bool deck = false}) {
    final here = native(p, d, deck: deck);
    final web = p.website != null;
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
      return deck || !d.windows ? 'Linux' : 'Windows';
    }
    if (p.website != null) return 'Website';
    return [
      if (p.windowsAsset != null || managedWindows(p)) 'Windows',
      if (p.linuxX64 != null) 'Linux',
      if (p.packageId != null) 'Android',
      if (p.windowsAsset == null && p.linuxX64 == null && p.packageId == null)
        'No compatible build',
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
