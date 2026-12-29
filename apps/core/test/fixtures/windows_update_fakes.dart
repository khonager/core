import 'dart:async';
import 'dart:io';
import 'package:core_app/data/linux_download.dart' show LinuxBuild;
import 'package:core_app/data/windows_games.dart';
import 'package:core_app/domain/project.dart';
import 'package:core_app/platform/catalog_link.dart' show Item;
import 'package:core_app/platform/device.dart';

class TestWindowsDevice extends Device {
  @override
  bool get android => false;
  @override
  bool get windows => true;
  @override
  bool get linux => false;
  @override
  bool get windowsX64 => supported;
  bool supported = true;
}

// Keep the real catalog resolver. Only simulate verified local files and the
// transfer, including installLocal's failure-as-status behavior.
class TestWindowsGames extends WindowsGames {
  TestWindowsGames(super.library);
  final versions = <Item, String>{Item.odd: '1.5.0'};
  final calls = <String>[];
  bool fail = false;
  bool stop = false;
  Completer<void>? blocked;
  final started = Completer<void>();
  Item? inspecting;
  @override
  bool get busy =>
      blocked != null && !blocked!.isCompleted && started.isCompleted;
  @override
  double? get progress => 0.25;
  @override
  File? get verifiedExecutable => File('${inspecting!.name}.exe');

  @override
  Future<String?> installed(Item item) async {
    inspecting = item;
    return versions[item];
  }

  @override
  Future<void> installLocal(Project p, {LinuxBuild? approved}) async {
    final item = WindowsGames.localItem(p)!;
    final guard = updateGuard!;
    if (!guard(versions[item], verifiedExecutable)) throw StateError('Veto');
    calls.add(p.id);
    if (!started.isCompleted) started.complete();
    status = 'Downloading…';
    notifyListeners();
    if (blocked != null) await blocked!.future;
    if (stop || fail || !guard(versions[item], verifiedExecutable)) return;
    versions[item] = approved!.version;
  }

  @override
  void cancel() {
    stop = true;
    if (blocked?.isCompleted == false) blocked!.complete();
  }
}
