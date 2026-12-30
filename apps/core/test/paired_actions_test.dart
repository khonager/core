import 'package:core_app/ui/paired_actions.dart';
import 'package:core_app/ui/theme.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final (size, scale, stacked) in [
    (const Size(1280, 800), 1.0, false),
    (const Size(610, 440), 1.25, false),
    (const Size(390, 844), 1.0, false),
    (const Size(320, 640), 2.0, true),
    (const Size(568, 320), 2.0, true),
  ]) {
    testWidgets('Equal confirmation surfaces at $size, text $scale', (t) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      bool? approved;
      await t.pumpWidget(
        MaterialApp(
          theme: coreTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: FilledButton(
                  onPressed: () async {
                    approved = await showDialog<bool>(
                      context: context,
                      builder: (context) => CoreActionDialog(
                        title: const Text('Update Core?'),
                        content: const Text(
                          'Your installed games and saves will stay here.',
                        ),
                        actions: [
                          TextButton(
                            autofocus: true,
                            onPressed: () => Navigator.pop(context, false),
                            child: const Text('Close'),
                          ),
                          FilledButton(
                            onPressed: () => Navigator.pop(context, true),
                            child: const Text('Update and reopen Core'),
                          ),
                        ],
                      ),
                    );
                  },
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('Open'));
      await t.pumpAndSettle();
      Finder surface(Type type) => find.descendant(
        of: find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(type),
        ),
        matching: find.byType(Material),
      );
      final close = surface(TextButton);
      final update = surface(FilledButton);
      final a = t.getRect(close);
      final b = t.getRect(update);
      final surfaceSize = t.getSize(close);
      expect(t.getSize(update), surfaceSize);
      expect(a.height, greaterThanOrEqualTo(48));
      expect(a.width, greaterThanOrEqualTo(48));
      expect(stacked ? b.top - a.bottom : b.left - a.right, closeTo(12, .001));
      expect(a.left, greaterThanOrEqualTo(16));
      expect(b.right, lessThanOrEqualTo(size.width - 16));
      expect(
        t.widget<Material>(close).color,
        isNot(t.widget<Material>(update).color),
      );
      expect(t.takeException(), isNull);
      expect(close.hitTestable(), findsOneWidget);
      final focus = FocusManager.instance.primaryFocus!;
      expect(
        focus.focusInDirection(
          stacked ? TraversalDirection.down : TraversalDirection.right,
        ),
        isTrue,
      );
      await t.pumpAndSettle();
      expect(update.hitTestable(), findsOneWidget);
      expect(t.getSize(close), surfaceSize);
      expect(t.getSize(update), surfaceSize);
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(approved, isTrue);
    });
  }
}
