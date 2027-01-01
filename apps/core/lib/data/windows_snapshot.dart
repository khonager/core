/// Memory only. This cache never stores an executable, URL or authorization.
class WindowsSnapshot {
  static final _sessions = Expando<Map<String, WindowsSnapshot>>();
  static WindowsSnapshot forProject(Object library, String id) {
    final map = _sessions[library] ??= <String, WindowsSnapshot>{};
    return map.putIfAbsent(id, WindowsSnapshot.new);
  }

  static void clear(Object library) {
    _sessions[library]?.clear();
  }

  static void invalidate(Object library, String id) {
    _sessions[library]?.remove(id);
  }

  DateTime? _checked;
  Future<String?>? _pending;
  String? version;
  bool get fresh {
    final last = _checked;
    if (last == null) return false;
    final age = DateTime.now().difference(last);
    return !age.isNegative && age < const Duration(seconds: 30);
  }

  Future<String?> inspect(Future<String?> Function() load) {
    if (fresh) return Future.value(version);
    return _pending ??= load()
        .then((result) {
          version = result;
          _checked = DateTime.now();
          return result;
        })
        .whenComplete(() => _pending = null);
  }
}
