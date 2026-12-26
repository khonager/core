import 'dart:io';

import 'package:core_app/platform/linux_gamepad.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'virtual_controller.dart';

void main() {
  test('A/B and bumpers fire once per press and require release on attach', () {
    final keys = GamepadKeys();
    expect(keys.sample(1, 0, 0, 0), isNull);
    for (final (index, expected) in [
      (0, LogicalKeyboardKey.enter),
      (1, LogicalKeyboardKey.escape),
      (9, LogicalKeyboardKey.shiftLeft),
      (10, LogicalKeyboardKey.tab),
    ]) {
      keys.sample(0, 0, 0, 0);
      expect(keys.sample(1 << index, 0, 0, 10), expected);
      expect(keys.sample(1 << index, 0, 0, 500), isNull);
    }
  });

  test('D-pad overrides the analog stick and repeats only after a delay', () {
    for (final (index, expected) in [
      (11, LogicalKeyboardKey.arrowUp),
      (12, LogicalKeyboardKey.arrowDown),
      (13, LogicalKeyboardKey.arrowLeft),
      (14, LogicalKeyboardKey.arrowRight),
    ]) {
      final keys = GamepadKeys();
      final mask = 1 << index;
      expect(keys.sample(mask, 24500, 0, 0), expected);
      expect(keys.sample(mask, 24500, 0, 360), isNull);
      expect(keys.sample(mask, 24500, 0, 380), expected);
      expect(keys.sample(mask, 24500, 0, 440), isNull);
      expect(keys.sample(mask, 24500, 0, 500), expected);
      expect(keys.sample(0, 0, 0, 520), isNull);
    }
  });

  test('analog navigation handles center drift and dominant direction', () {
    final keys = GamepadKeys();
    expect(keys.sample(0, 14000, -5000, 0), isNull);
    expect(keys.sample(0, 32000, -500, 20), LogicalKeyboardKey.arrowRight);
    expect(keys.sample(0, 15000, -500, 40), isNull);
    expect(keys.sample(0, 17500, -500, 60), isNull);
    expect(keys.sample(0, -19000, -500, 80), LogicalKeyboardKey.arrowLeft);
    expect(keys.sample(0, -2000, 26000, 100), LogicalKeyboardKey.arrowDown);
    expect(keys.sample(0, 18000, -27000, 120), LogicalKeyboardKey.arrowUp);
    expect(keys.sample(0, 0, 0, 130), isNull);
  });

  testWidgets('SDL2 virtual controller connects, navigates, and reconnects', (
    tester,
  ) async {
    final events = <LogicalKeyboardKey>[];
    final reader = LinuxGamepad(onKey: events.add);
    reader.start();
    addTearDown(reader.dispose);
    const tick = Duration(milliseconds: 25);
    try {
      for (var i = 0; i < 2; i++) {
        await withVirtualController(tester, (button, axis) async {
          button(0, 1);
          await tester.pump(tick);
          button(0, 0);
          axis(0, -26000);
          await tester.pump(tick);
          axis(0, 0);
          button(12, 1);
          await tester.pump(tick);
          expect(events, [
            LogicalKeyboardKey.enter,
            LogicalKeyboardKey.arrowLeft,
            LogicalKeyboardKey.arrowDown,
          ]);
          events.clear();
        });
        await tester.pump(tick);
      }
    } finally {
      reader.dispose();
    }
    await tester.pump(const Duration(seconds: 1));
    expect(events, isEmpty);
  }, skip: !Platform.isLinux);
}
