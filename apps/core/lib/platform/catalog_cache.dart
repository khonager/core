/// The Linux entry point injects a dedicated on-disk catalog. Tests can
/// exercise the feed without touching a user's actual profile.
abstract interface class CatalogCache {
  CatalogCache get eosHistory;
  String? read();
  Future<void> replace(String data, void Function(String?) checkCurrent);
}

CatalogCache? openCatalogCache({
  bool windowsApps = false,
  bool extra = false,
  bool gram = false,
  bool shadow = false,
}) => null;
