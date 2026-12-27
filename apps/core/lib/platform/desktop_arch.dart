import 'dart:ffi' show Abi;

bool get windowsX64 => Abi.current() == Abi.windowsX64;
bool get linuxX64 => Abi.current() == Abi.linuxX64;
