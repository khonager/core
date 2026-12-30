import 'dart:async';
import 'package:core_app/data/update_queue.dart';
import 'package:core_app/ui/theme.dart';
import 'package:core_app/ui/updates_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class Offers extends UpdateSource {
  Offers(this.items);
  List<UpdateItem> items;
  bool offline = false;
  @override
  Future<List<UpdateItem>> scan({required bool refresh}) async {
    if (offline) throw StateError('network');
    return items;
  }
}

UpdateItem offer(
  String id,
  Future<UpdateResult> Function(UpdateRun) apply, {
  String? disabled,
  String old = '1.0.0',
  String next = '1.1.0',
}) => UpdateItem(
  id: id,
  title: id,
  installed: old,
  version: next,
  self: id == 'Core',
  development: id != 'App',
  bytes: 1000000,
  binding: '$id/$old/$next',
  disabledReason: disabled,
  apply: apply,
);

Future<void> open(
  WidgetTester tester,
  Offers source, {
  Size size = const Size(360, 720),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: coreTheme(),
      home: UpdatesScreen(source: source),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  for (final (width, scale) in [(360.0, 1.0), (320.0, 2.0), (390.0, 1.5)]) {
    testWidgets(
      'Updates keep actions aligned at $width dp and ${scale}x text',
      (t) async {
        t.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        const trace = '0.1.0-dev.93 to 0.1.0-dev.94';
        const sync = '1.1.22-dev.630 to 1.1.22-dev.646';
        final selected = <String>[];
        Future<UpdateResult> select(String id) async {
          selected.add(id);
          return UpdateResult.installed;
        }

        await open(
          t,
          Offers([
            offer(
              'Trace',
              (_) => select('Trace'),
              old: '0.1.0-dev.93',
              next: '0.1.0-dev.94',
            ),
            offer(
              'TypeSync',
              (_) => select('TypeSync'),
              old: '1.1.22-dev.630',
              next: '1.1.22-dev.646',
            ),
          ]),
          size: Size(width, 800),
        );
        final buttons = find.widgetWithText(FilledButton, 'Update');
        expect(buttons, findsNWidgets(2));
        for (final (i, version) in [trace, sync].indexed) {
          final label = find.text(version);
          final button = t.getRect(buttons.at(i));
          expect(button.right, closeTo(width - 32, 0.1));
          expect(button.height, greaterThanOrEqualTo(48));
          expect(t.getCenter(label).dy, closeTo(button.center.dy, 0.1));
          expect(t.getRect(label).right, lessThanOrEqualTo(button.left - 8));
          final text = t.widget<Text>(label);
          expect(text.maxLines, 1);
          expect(text.overflow, TextOverflow.ellipsis);
          expect(t.getSemantics(label).label, contains(version));
        }
        await t.ensureVisible(buttons.last);
        await t.pumpAndSettle();
        await t.tap(buttons.last);
        await t.pumpAndSettle();
        expect(selected, ['TypeSync']);
        expect(find.text('Trace'), findsOneWidget);
        expect(find.text('TypeSync'), findsNothing);
      },
    );
  }

  testWidgets('No updates and a failed refresh are distinct, retry recovers', (
    t,
  ) async {
    final source = Offers([]);
    await open(t, source);
    expect(find.text('You’re up to date'), findsOneWidget);
    expect(find.text('Update all'), findsNothing);
    source.offline = true;
    await t.tap(find.text('Check again'));
    await t.pumpAndSettle();
    expect(find.text('Check incomplete'), findsOneWidget);
    source.offline = false;
    source.items = [offer('App', (_) async => UpdateResult.installed)];
    await t.tap(find.text('Try again'));
    await t.pumpAndSettle();
    expect(find.text('1 update available'), findsOneWidget);
  });

  testWidgets(
    'Individual action leaves other apps alone, duplicate taps cannot start a second job',
    (t) async {
      final done = Completer<UpdateResult>();
      var calls = 0;
      final a = offer('App', (run) async {
        calls++;
        run.report('Downloading', progress: .5, cancel: () {});
        return done.future;
      });
      final b = offer('Game', (_) async => throw StateError('not requested'));
      await open(
        t,
        Offers([
          a,
          a,
          b,
          offer('Current', b.apply, next: '1.0.0'),
          offer('Missing', b.apply, old: ''),
        ]),
      );
      expect(find.text('2 updates available'), findsOneWidget);
      expect(find.text('Stable · 1 MB'), findsOneWidget);
      expect(find.text('Development · 1 MB'), findsOneWidget);
      expect(find.text('Current'), findsNothing);
      expect(find.text('Missing'), findsNothing);
      await t.tap(find.text('Update').first);
      await t.tap(find.text('Update').first);
      await t.pump();
      expect(find.text('Downloading 50%'), findsOneWidget);
      expect(calls, 1);
      done.complete(UpdateResult.installed);
      await t.pumpAndSettle();
      expect(find.text('Game'), findsOneWidget);
      expect(find.text('App'), findsNothing);
      expect(find.text('Update'), findsOneWidget);
    },
  );

  testWidgets(
    'Batch retry updates failed items then stages Core, skipping disabled games',
    (t) async {
      final log = <String>[];
      final source = Offers([
        offer('Core', (_) async {
          log.add('Core');
          return UpdateResult.restart;
        }),
        offer('App', (_) async {
          log.add('App');
          if (log.length == 1) throw const UpdateFailure('Lost connection');
          return UpdateResult.installed;
        }),
        offer('Game', (_) async {
          log.add('Game');
          return UpdateResult.installed;
        }),
        offer('Open', (_) async {
          log.add('Open');
          return UpdateResult.installed;
        }, disabled: 'Close this game.'),
      ]);
      await open(t, source, size: const Size(1280, 800));
      await t.tap(find.text('Update all'));
      await t.pumpAndSettle();
      expect(log, ['App', 'Game']);
      expect(find.text('Lost connection'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      await t.tap(find.text('Update all'));
      await t.pumpAndSettle();
      expect(log, ['App', 'Game', 'App', 'Core']);
      expect(find.text('Ready on restart'), findsOneWidget);
      expect(find.text('Close this game.'), findsOneWidget);
    },
  );

  testWidgets(
    'Cancel all cancels the download and waiting work without interrupting an installer',
    (t) async {
      final cancelled = Completer<void>();
      var calls = 0;
      final source = Offers([
        offer('App', (run) async {
          calls++;
          run.report('Downloading', cancel: cancelled.complete);
          await cancelled.future;
          run.check();
          return UpdateResult.installed;
        }),
        offer('Core', (_) async {
          calls++;
          return UpdateResult.restart;
        }),
      ]);
      await open(t, source);
      await t.tap(find.text('Update all'));
      await t.pump();
      expect(find.text('Queued'), findsOneWidget);
      await t.tap(find.text('Cancel all'));
      await t.pumpAndSettle();
      expect(cancelled.isCompleted, isTrue);
      expect(calls, 1);
      expect(find.text('Retry'), findsNWidgets(2));
    },
  );

  testWidgets(
    'Installation review and full download both require an explicit decision',
    (t) async {
      final source = Offers([
        offer(
          'A long app title on a phone',
          (run) async {
            if (!await run.confirm(
              'Full game?',
              'Download the full game?',
              'Download full',
            )) {
              return UpdateResult.skipped;
            }
            if (!await run.waitForReview('Ready to install', 'Install')) {
              return UpdateResult.skipped;
            }
            return UpdateResult.installed;
          },
          old: '0.1.0-dev.112',
          next: '0.1.0-dev.113',
        ),
      ]);
      await open(t, source, size: const Size(320, 640));
      await t.tap(find.text('Update'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      await t.tap(find.text('Retry'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      await t.tap(find.text('Download full'));
      await t.pumpAndSettle();
      expect(find.text('Ready to install'), findsOneWidget);
      final install = find.widgetWithText(FilledButton, 'Install');
      final cancel = find.widgetWithText(TextButton, 'Cancel');
      expect(t.getSize(install), t.getSize(cancel));
      expect(t.getRect(cancel).top - t.getRect(install).bottom, 12);
      await t.tap(find.text('Install'));
      await t.pumpAndSettle();
      expect(find.text('You’re up to date'), findsOneWidget);
    },
  );

  test(
    'Cancelling queued work while an installer commits does not cancel that commit',
    () async {
      final finish = Completer<UpdateResult>();
      final source = Offers([
        offer('Game', (run) {
          run.report('Installing');
          return finish.future;
        }),
        offer('Core', (_) async => UpdateResult.restart),
      ]);
      final q = UpdateQueue(source, (_, _, _) async => false);
      addTearDown(q.dispose);
      await q.scan();
      final batch = q.start();
      q.cancelAll();
      finish.complete(UpdateResult.installed);
      await batch;
      expect(q.rows.map((r) => r.stage), [
        UpdateStage.done,
        UpdateStage.cancelled,
      ]);
    },
  );
}
