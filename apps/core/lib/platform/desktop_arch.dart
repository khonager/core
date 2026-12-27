import 'dart:ffi' show Abi;

bool get windowsX64 => Abi.current() == Abi.windowsX64;
