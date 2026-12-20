import 'package:core_app/domain/project.dart';
import 'package:core_app/main.dart';
import 'package:core_app/ui/build_activity.dart';
import 'package:core_app/ui/details_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'widget_test.dart' show AndroidTestDevice, library;

void main() {
  testWidgets('a broken tablet build card stays compact and can be retried', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1152, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final lib = (await tester.runAsync(
      () => library(device: AndroidTestDevice()),
    ))!;
    addTearDown(lib.dispose);
    final original = ErrorWidget.builder;
    installBuildActivityFallback();
    try {
      await tester.pumpWidget(CoreApp(library: lib));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'TipStroke');
      await tester.pumpAndSettle();
      await tester.tap(find.text('TipStroke').last);
      await tester.pumpAndSettle();
      final scroll = find
          .descendant(
            of: find.byType(DetailsScreen),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.text('Build activity'),
        240,
        scrollable: scroll,
      );
      await tester.pumpAndSettle();
      expect(find.text('Build passed'), findsOneWidget);

      final state = lib.states['tipstroke']!;
      state.buildDetails[3] = BuildDetails(
        jobs: [
          BuildJob({'steps': 'invalid'}),
        ],
      );
      lib.changed();
      await tester.pump();
      expect(tester.takeException(), isA<TypeError>());
      await tester.pumpAndSettle();
      expect(
        find.text('Core couldn’t display build activity.'),
        findsOneWidget,
      );
      expect(tester.getSize(find.byType(BuildActivity)).height, lessThan(160));
      expect(find.text('Open GitHub Actions').hitTestable(), findsOneWidget);
      expect(find.text('Recent commits'), findsOneWidget);
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('Build passed'), findsOneWidget);
      expect(find.text('Retry'), findsNothing);
      expect(tester.takeException(), isNull);
    } finally {
      ErrorWidget.builder = original;
    }
  });
}
