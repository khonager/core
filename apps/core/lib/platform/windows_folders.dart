import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';

Never _unsafe() => throw const FileSystemException(
  'Choose a regular local folder without links or junctions.',
);

final _unsafeName = RegExp(r'[\x00-\x1f<>:"|?*]|[ .]$');
final _device = RegExp(
  r'^(CON|PRN|AUX|NUL|CONIN\$|CONOUT\$|LPT[0-9¹²³]|COM[0-9¹²³])$',
  caseSensitive: false,
);

/// Syntactic checks only. Do not canonicalize away an unsafe ancestor.
/// Core builds paths with / as well as \, even on Windows.
String windowsLocalPath(String path) {
  final normal = path.replaceAll('/', r'\');
  if (!RegExp(r'^[A-Za-z]:\\').hasMatch(normal) || normal.length >= 260) {
    _unsafe();
  }
  if (normal.length == 3) return normal;
  for (final part in normal.substring(3).split(r'\')) {
    if (part.isEmpty ||
        part.length > 255 ||
        _unsafeName.hasMatch(part) ||
        _device.hasMatch(part.split('.').first.trimRight())) {
      _unsafe();
    }
  }
  return normal;
}

/// A failed attribute read with no error is inconclusive. Probe the same
/// component once more for this or a transient lock. Neither attempt may
/// classify an unknown error as absence or follow a reparse point.
bool windowsPathComponent(
  Win32Result<int> Function() probe, {
  required bool mayBeMissing,
  required bool directoryRequired,
}) {
  const invalid = 0xffffffff;
  var attr = probe();
  if (attr.value == invalid &&
      (attr.error == ERROR_SUCCESS ||
          attr.error == ERROR_SHARING_VIOLATION ||
          attr.error == ERROR_LOCK_VIOLATION)) {
    attr = probe();
  }
  if (attr.value == invalid) {
    if (mayBeMissing &&
        (attr.error == ERROR_FILE_NOT_FOUND ||
            attr.error == ERROR_PATH_NOT_FOUND)) {
      return false;
    }
    throw FileSystemException(
      'Cannot verify the local folder (Windows error ${attr.error.code}).',
    );
  }
  if (attr.value & FILE_ATTRIBUTE_REPARSE_POINT != 0 ||
      (directoryRequired && attr.value & FILE_ATTRIBUTE_DIRECTORY == 0)) {
    _unsafe();
  }
  return true;
}

void checkWindowsPath(String path, {bool allowMissing = false}) {
  if (!Platform.isWindows) {
    // Allow the non-Windows test harness to use real disposable directories.
    if (!path.startsWith('/')) _unsafe();
    var prefix = '';
    for (final part in path.split('/').skip(1)) {
      if (part == '.' || part == '..' || part.isEmpty) _unsafe();
      prefix += '/$part';
      final type = FileSystemEntity.typeSync(prefix, followLinks: false);
      if (type == FileSystemEntityType.notFound && allowMissing) continue;
      if (type != FileSystemEntityType.directory &&
          !(prefix == path && type == FileSystemEntityType.file)) {
        _unsafe();
      }
    }
    return;
  }

  final normal = windowsLocalPath(path);
  using((arena) {
    final root = normal.substring(0, 3);
    final drive = GetDriveType(arena.pcwstr(root));
    if (drive != DRIVE_FIXED && drive != DRIVE_REMOVABLE) _unsafe();
    // Reject SUBST and network aliases which hide ancestors of the path.
    final volume = arena.pwstrBuffer(1024);
    final result = QueryDosDevice(
      arena.pcwstr(root.substring(0, 2)),
      volume,
      1024,
    );
    if (result.value == 0 ||
        !RegExp(
          r'^\\Device\\HarddiskVolume[0-9]+$',
        ).hasMatch(volume.toDartString())) {
      _unsafe();
    }
    var end = 3;
    while (true) {
      final prefix = arena.pcwstr(normal.substring(0, end));
      if (!windowsPathComponent(
        () => GetFileAttributes(prefix),
        mayBeMissing: allowMissing && end > 3,
        directoryRequired: end < normal.length,
      )) {
        return;
      }
      if (end == normal.length) break;
      final next = normal.indexOf(r'\', end + 1);
      end = next < 0 ? normal.length : next;
    }
  });
}

void checkWindowsFolder(Directory folder) {
  checkWindowsPath(folder.path);
  if (FileSystemEntity.typeSync(folder.path, followLinks: false) !=
      FileSystemEntityType.directory) {
    _unsafe();
  }
}

int windowsFreeBytes(Directory folder) {
  checkWindowsFolder(folder);
  if (!Platform.isWindows) throw UnsupportedError('Windows only');
  return using((arena) {
    final free = arena<Uint64>();
    final path = arena.pcwstr(windowsLocalPath(folder.path));
    if (!GetDiskFreeSpaceEx(path, free, null, null).value) {
      throw const FileSystemException('Cannot check available space.');
    }
    return free.value;
  });
}

// OPEN_EXISTING never creates or truncates a file. Denied access, a mapped
// executable, a sharing violation or a missing file all veto a transfer.
bool windowsExecutableIdle(File executable) {
  if (!Platform.isWindows) return false;
  try {
    checkWindowsPath(executable.path);
    return using((arena) {
      final file = CreateFile(
        arena.pcwstr(windowsLocalPath(executable.path)),
        GENERIC_WRITE,
        FILE_SHARE_NONE,
        null,
        OPEN_EXISTING,
        FILE_FLAG_OPEN_REPARSE_POINT,
        null,
      ).value;
      return file != INVALID_HANDLE_VALUE && CloseHandle(file).value;
    });
  } catch (_) {
    return false;
  }
}

void checkWritableWindowsFolder(Directory folder) {
  checkWindowsFolder(folder);
  if (!Platform.isWindows) return;
  using((arena) {
    final dir = CreateFile(
      arena.pcwstr(windowsLocalPath(folder.path)),
      FILE_ADD_SUBDIRECTORY,
      FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
      null,
      OPEN_EXISTING,
      FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT,
      null,
    ).value;
    if (dir == INVALID_HANDLE_VALUE || !CloseHandle(dir).value) {
      throw const FileSystemException('Cannot create folders here.');
    }
  });
}

// Run Shell COM on one worker thread, never across an await. The Windows
// platform thread remains free to dispatch messages to the owner window.
T _shell<T>(T Function(Arena) action) {
  final result = CoInitializeEx(
    COINIT_APARTMENTTHREADED | COINIT_DISABLE_OLE1DDE,
  );
  if (result.isError) throw WindowsException(result);
  try {
    return using(action);
  } finally {
    CoUninitialize();
  }
}

String? _choose() => _shell((arena) {
  final owner = GetForegroundWindow();
  final process = arena<Uint32>();
  if (GetWindowThreadProcessId(owner, process) == 0 || process.value != pid) {
    throw const FileSystemException('Bring Core to the front and try again.');
  }
  final dialog = arena.com<IFileOpenDialog>(FileOpenDialog);
  dialog.setOptions(
    dialog.getOptions() |
        FOS_PICKFOLDERS |
        FOS_FORCEFILESYSTEM |
        FOS_PATHMUSTEXIST |
        FOS_NOCHANGEDIR |
        FOS_DONTADDTORECENT |
        FOS_NODEREFERENCELINKS,
  );
  dialog.setTitle(arena.pcwstr('Choose an installation folder'));
  try {
    dialog.show(owner);
  } on WindowsException catch (e) {
    if (e.hr == HRESULT.fromWin32(ERROR_CANCELLED)) return null;
    rethrow;
  }
  final item = dialog.getResult();
  if (item == null) _unsafe();
  final path = arena.adopt(item).getDisplayName(SIGDN_FILESYSPATH);
  try {
    return path.toDartString();
  } finally {
    CoTaskMemFree(path);
  }
});

Future<Directory?> pickWindowsFolder() async {
  if (!Platform.isWindows) throw UnsupportedError('Windows only');
  final path = await Isolate.run(_choose);
  if (path == null) return null;
  final folder = Directory(windowsLocalPath(path));
  checkWritableWindowsFolder(folder);
  return folder;
}

Future<void> openWindowsFolder(Directory folder) async {
  if (!Platform.isWindows) throw UnsupportedError('Windows only');
  checkWindowsFolder(folder);
  final path = windowsLocalPath(folder.path);
  await Isolate.run(() => _reveal(path));
}

// The Shell receives a folder PIDL, never a shell command or Explorer
// argument string. A zero item count selects the folder in its parent.
void _reveal(String path) => _shell((arena) {
  checkWindowsFolder(Directory(path));
  final shell = DynamicLibrary.open('shell32.dll');
  final identify = shell
      .lookupFunction<
        Pointer<Void> Function(Pointer<Utf16>),
        Pointer<Void> Function(Pointer<Utf16>)
      >('ILCreateFromPathW');
  final show = shell
      .lookupFunction<
        Int32 Function(Pointer<Void>, Uint32, Pointer<Pointer<Void>>, Uint32),
        int Function(Pointer<Void>, int, Pointer<Pointer<Void>>, int)
      >('SHOpenFolderAndSelectItems');
  final id = identify(arena.pcwstr(path));
  if (id == nullptr) _unsafe();
  try {
    final result = HRESULT(show(id, 0, nullptr, 0));
    if (result.isError) throw WindowsException(result);
  } finally {
    CoTaskMemFree(id);
  }
});

/// Physical identity survives a same-volume rename, unlike the pathname.
/// Fail closed on links, unreadable IDs and files with additional hard links.
String windowsObjectId(FileSystemEntity entry, {String? deleteIdentity}) {
  checkWindowsPath(entry.path);
  if (!Platform.isWindows) _unsafe();
  return using((arena) {
    final handle = CreateFile(
      arena.pcwstr(windowsLocalPath(entry.path)),
      deleteIdentity == null
          ? FILE_READ_ATTRIBUTES
          : FILE_READ_ATTRIBUTES | DELETE,
      deleteIdentity == null
          ? FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE
          : FILE_SHARE_NONE,
      null,
      OPEN_EXISTING,
      FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT,
      null,
    ).value;
    if (handle == INVALID_HANDLE_VALUE) _unsafe();
    try {
      final info = arena<BY_HANDLE_FILE_INFORMATION>();
      if (!GetFileInformationByHandle(handle, info).value) _unsafe();
      final v = info.ref;
      if ((v.dwFileAttributes & 0x400) != 0 ||
          (entry is File && v.nNumberOfLinks != 1) ||
          v.dwVolumeSerialNumber == 0 ||
          (v.nFileIndexHigh == 0 && v.nFileIndexLow == 0)) {
        _unsafe();
      }
      final id = [
        v.dwVolumeSerialNumber,
        v.nFileIndexHigh,
        v.nFileIndexLow,
        v.ftCreationTime.dwHighDateTime,
        v.ftCreationTime.dwLowDateTime,
        if (entry is File) ...[
          v.ftLastWriteTime.dwHighDateTime,
          v.ftLastWriteTime.dwLowDateTime,
          v.nFileSizeHigh,
          v.nFileSizeLow,
        ],
      ].join('-');
      if (deleteIdentity != null) {
        if (id != deleteIdentity) _unsafe();
        final disposition = arena<Int32>()..value = 1;
        if (!SetFileInformationByHandle(
          handle,
          FileDispositionInfo,
          disposition,
          sizeOf<Int32>(),
        ).value) {
          _unsafe();
        }
      }
      return id;
    } finally {
      CloseHandle(handle);
    }
  });
}
