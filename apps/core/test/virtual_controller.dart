import 'dart:ffi';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

/// Keep a separate SDL reference so the virtual hardware remains present
/// while Core hands off the controller to a game and reacquires it on return.
Future<void> withVirtualController(
  WidgetTester tester,
  Future<void> Function(void Function(int, int), void Function(int, int))
  exercise,
) async {
  late final DynamicLibrary sdl;
  try {
    sdl = DynamicLibrary.open('libSDL2-2.0.so.0');
  } on ArgumentError {
    if (Platform.environment['CORE_TEST_TEMP_PROFILE'] == '1') {
      fail('Linux controller CI requires SDL2 with virtual joystick support.');
    }
    markTestSkipped('SDL2 is optional');
    return;
  }
  if (!sdl.providesSymbol('SDL_JoystickAttachVirtual')) {
    if (Platform.environment['CORE_TEST_TEMP_PROFILE'] == '1') {
      fail('Linux controller CI requires SDL2 with virtual joystick support.');
    }
    markTestSkipped('SDL2 version predates virtual joysticks');
    return;
  }
  final attach = sdl
      .lookupFunction<
        Int32 Function(Int32, Int32, Int32, Int32),
        int Function(int, int, int, int)
      >('SDL_JoystickAttachVirtual');
  final detach = sdl.lookupFunction<Int32 Function(Int32), int Function(int)>(
    'SDL_JoystickDetachVirtual',
  );
  final open = sdl
      .lookupFunction<
        Pointer<Void> Function(Int32),
        Pointer<Void> Function(int)
      >('SDL_JoystickOpen');
  final close = sdl
      .lookupFunction<
        Void Function(Pointer<Void>),
        void Function(Pointer<Void>)
      >('SDL_JoystickClose');
  final button = sdl
      .lookupFunction<
        Int32 Function(Pointer<Void>, Int32, Uint8),
        int Function(Pointer<Void>, int, int)
      >('SDL_JoystickSetVirtualButton');
  final axis = sdl
      .lookupFunction<
        Int32 Function(Pointer<Void>, Int32, Int16),
        int Function(Pointer<Void>, int, int)
      >('SDL_JoystickSetVirtualAxis');

  final init = sdl.lookupFunction<Int32 Function(Uint32), int Function(int)>(
    'SDL_InitSubSystem',
  );
  final quit = sdl.lookupFunction<Void Function(Uint32), void Function(int)>(
    'SDL_QuitSubSystem',
  );
  expect(init(0x2000), 0);
  try {
    final id = attach(1, 6, 15, 0);
    expect(id, greaterThanOrEqualTo(0));
    final joystick = open(id);
    expect(joystick, isNot(nullptr));
    try {
      await tester.pump(const Duration(milliseconds: 510));
      await exercise(
        (index, value) => expect(button(joystick, index, value), 0),
        (index, value) => expect(axis(joystick, index, value), 0),
      );
    } finally {
      close(joystick);
      expect(detach(id), 0);
    }
  } finally {
    quit(0x2000);
  }
}
