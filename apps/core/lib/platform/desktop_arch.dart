import 'dart:ffi' show Abi;

bool get macArm64 => Abi.current() == Abi.macosArm64;
bool get macUniversal =>
    Abi.current() == Abi.macosArm64 || Abi.current() == Abi.macosX64;
bool get windowsX64 => Abi.current() == Abi.windowsX64;
bool get linuxX64 => Abi.current() == Abi.linuxX64;
