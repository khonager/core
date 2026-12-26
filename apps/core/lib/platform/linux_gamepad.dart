import 'dart:async';
import 'dart:ffi';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Optional, nonexclusive SDL2 input for the Linux library. Keyboard and
/// Steam Input keyboard profiles work unchanged when SDL isn't present.
class LinuxGamepad {
  LinuxGamepad({required this.onKey});

  final void Function(LogicalKeyboardKey) onKey;
  final _clock = Stopwatch();
  Timer? _timer;
  _Sdl? _sdl;
  Pointer<Void> _pad = nullptr;
  GamepadKeys _keys = GamepadKeys();
  bool _ownsJoystickQueue = false;

  void start() {
    if (!Platform.isLinux || _sdl != null) return;
    try {
      final sdl = _Sdl(DynamicLibrary.open('libSDL2-2.0.so.0'));
      _ownsJoystickQueue = sdl.wasInit(_joystick) == 0;
      if (sdl.init(_controller) != 0) return;
      _sdl = sdl;
    } on ArgumentError {
      // Missing library or symbols, e.g. a minimal desktop runtime.
      return;
    }
    _clock.start();
    // A held direction must not request focus during the first build.
    _timer = Timer(Duration.zero, _poll);
  }

  void _poll() {
    final sdl = _sdl;
    if (sdl == null) return;
    // State polling avoids any global capture, video subsystem or SDL window.
    sdl.update();
    if (_ownsJoystickQueue) {
      // Only discard this process's joystick and controller event ranges.
      sdl.flush(0x600, 0x65f);
    }
    if (_pad != nullptr && sdl.attached(_pad) == 0) {
      sdl.close(_pad);
      _pad = nullptr;
      _keys = GamepadKeys();
    }
    if (_pad == nullptr) {
      final count = sdl.count();
      for (var i = 0; i < count; i++) {
        if (sdl.recognized(i) == 0) continue;
        _pad = sdl.open(i);
        if (_pad != nullptr) break;
      }
    }
    _timer = Timer(Duration(milliseconds: _pad == nullptr ? 500 : 20), _poll);
    if (_pad == nullptr) return;

    var mask = 0;
    for (final index in const [0, 1, 9, 10, 11, 12, 13, 14]) {
      if (sdl.button(_pad, index) != 0) mask |= 1 << index;
    }
    final key = _keys.sample(
      mask,
      sdl.axis(_pad, 0),
      sdl.axis(_pad, 1),
      _clock.elapsedMilliseconds,
    );
    if (key != null) onKey(key);
  }

  void dispose() {
    _timer?.cancel();
    _clock.stop();
    if (_pad != nullptr) _sdl!.close(_pad);
    _pad = nullptr;
    _sdl?.quit(_controller);
    _sdl = null;
    _keys = GamepadKeys();
  }
}

/// SDL_GameControllerButton indexes and SDL_CONTROLLER_AXIS_LEFTX / LEFTY.
/// Only directions repeat. Held confirm/back buttons must first be released
/// when attaching a pad or opening Core.
@visibleForTesting
class GamepadKeys {
  static const _actions = {
    1: LogicalKeyboardKey.escape,
    0: LogicalKeyboardKey.enter,
    9: LogicalKeyboardKey.shiftLeft,
    10: LogicalKeyboardKey.tab,
  };
  static const _directions = {
    11: LogicalKeyboardKey.arrowUp,
    12: LogicalKeyboardKey.arrowDown,
    13: LogicalKeyboardKey.arrowLeft,
    14: LogicalKeyboardKey.arrowRight,
  };
  int _previous = 0xffff;
  LogicalKeyboardKey? _direction;
  int _next = 0;

  LogicalKeyboardKey? sample(int mask, int x, int y, int now) {
    final pressed = mask & ~_previous;
    _previous = mask;
    for (final action in _actions.entries) {
      if (pressed & (1 << action.key) != 0) return action.value;
    }
    final direction = _move(mask, x, y);
    if (_direction != direction) {
      _direction = direction;
      _next = now + 380;
      return direction;
    }
    if (direction == null || now < _next) return null;
    _next = now + 115;
    return direction;
  }

  LogicalKeyboardKey? _move(int mask, int x, int y) {
    for (final entry in _directions.entries) {
      if (mask & (1 << entry.key) != 0) return entry.value;
    }
    // Two thresholds prevent a noisy stick from retriggering on every tick.
    final threshold = _direction == null ? 16500 : 10500;
    if (x.abs() < threshold && y.abs() < threshold) return null;
    if (x.abs() > y.abs()) {
      return x < 0
          ? LogicalKeyboardKey.arrowLeft
          : LogicalKeyboardKey.arrowRight;
    }
    return y < 0 ? LogicalKeyboardKey.arrowUp : LogicalKeyboardKey.arrowDown;
  }
}

const _controller = 0x2000; // SDL_INIT_GAMECONTROLLER
const _joystick = 0x0200; // SDL_INIT_JOYSTICK

class _Sdl {
  _Sdl(DynamicLibrary lib)
    : init = lib.lookupFunction<Int32 Function(Uint32), int Function(int)>(
        'SDL_InitSubSystem',
      ),
      wasInit = lib.lookupFunction<Uint32 Function(Uint32), int Function(int)>(
        'SDL_WasInit',
      ),
      quit = lib.lookupFunction<Void Function(Uint32), void Function(int)>(
        'SDL_QuitSubSystem',
      ),
      count = lib.lookupFunction<Int32 Function(), int Function()>(
        'SDL_NumJoysticks',
      ),
      recognized = lib.lookupFunction<Int32 Function(Int32), int Function(int)>(
        'SDL_IsGameController',
      ),
      open = lib
          .lookupFunction<
            Pointer<Void> Function(Int32),
            Pointer<Void> Function(int)
          >('SDL_GameControllerOpen'),
      attached = lib
          .lookupFunction<
            Int32 Function(Pointer<Void>),
            int Function(Pointer<Void>)
          >('SDL_GameControllerGetAttached'),
      close = lib
          .lookupFunction<
            Void Function(Pointer<Void>),
            void Function(Pointer<Void>)
          >('SDL_GameControllerClose'),
      update = lib.lookupFunction<Void Function(), void Function()>(
        'SDL_GameControllerUpdate',
      ),
      flush = lib
          .lookupFunction<
            Void Function(Uint32, Uint32),
            void Function(int, int)
          >('SDL_FlushEvents'),
      button = lib
          .lookupFunction<
            Uint8 Function(Pointer<Void>, Int32),
            int Function(Pointer<Void>, int)
          >('SDL_GameControllerGetButton'),
      axis = lib
          .lookupFunction<
            Int16 Function(Pointer<Void>, Int32),
            int Function(Pointer<Void>, int)
          >('SDL_GameControllerGetAxis');

  final int Function(int) init, wasInit, recognized;
  final void Function(int) quit;
  final int Function() count;
  final Pointer<Void> Function(int) open;
  final int Function(Pointer<Void>) attached;
  final void Function(Pointer<Void>) close;
  final void Function() update;
  final void Function(int, int) flush;
  final int Function(Pointer<Void>, int) button, axis;
}
