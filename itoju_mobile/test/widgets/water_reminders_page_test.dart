import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:itoju_mobile/core/Storage/storage_class.dart';
import 'package:itoju_mobile/data/db/app_database.dart';
import 'package:itoju_mobile/data/providers.dart';
import 'package:itoju_mobile/features/settings/pages/water_reminders.dart';
import 'package:itoju_mobile/services/reminder_coordinator.dart';
import 'package:toastification/toastification.dart';

import '../helpers/fake_scheduler.dart';

void main() {
  late AppDatabase db;
  late FakeScheduler scheduler;

  setUpAll(() async => Hive.openBox(HiveKeys.appBox, bytes: Uint8List(0)));
  tearDownAll(() => Hive.close());

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    scheduler = FakeScheduler();
    for (final k in [
      HiveKeys.waterOn,
      HiveKeys.waterStartMinutes,
      HiveKeys.waterEndMinutes,
      HiveKeys.waterIntervalMinutes,
    ]) {
      await HiveStorage.delete(k);
    }
  });
  tearDown(() => db.close());

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1125, 2436);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    // Ahem (the test font) is ~2x as wide as a real font; scale text to match.
    tester.platformDispatcher.textScaleFactorTestValue = 0.55;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        reminderSchedulerProvider.overrideWithValue(scheduler),
      ],
      child: ScreenUtilInit(
        designSize: const Size(375, 812),
        builder: (_, __) => const ToastificationWrapper(
          child: MaterialApp(home: Scaffold(body: WaterRemindersPage())),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  /// Tears the tree down at the end and lets Drift's zero-length stream-cleanup
  /// timer fire, so no timer is left pending.
  void page(String name, Future<void> Function(WidgetTester tester) body) {
    testWidgets(name, (tester) async {
      await body(tester);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    });
  }

  SwitchListTile water(WidgetTester t) =>
      t.widget<SwitchListTile>(find.byKey(const Key('waterSwitch')));

  group('Water reminders page', () {
    page('has its own title and is off by default with no options', (tester) async {
      await pump(tester);
      expect(find.text('Water reminders'), findsNWidgets(2)); // title + switch
      expect(water(tester).value, isFalse);
      expect(find.byKey(const Key('waterStart')), findsNothing);
      expect(find.byKey(const Key('waterInterval120')), findsNothing);
    });

    page('switching on asks for permission when needed, saves, and schedules',
        (tester) async {
      scheduler.allowed = false;
      await pump(tester);

      await tester.tap(find.byKey(const Key('waterSwitch')));
      await tester.pumpAndSettle();

      expect(scheduler.requests, 1);
      expect(HiveStorage.get(HiveKeys.waterOn), true);
      expect(scheduler.waterCalls.last.on, isTrue);
      expect(find.text('From 8:00 AM'), findsOneWidget);
      expect(find.text('Until 8:00 PM'), findsOneWidget);
      expect(find.text('7 reminders a day'), findsOneWidget);
    });

    page('switching off saves it and never asks for permission', (tester) async {
      await HiveStorage.put(HiveKeys.waterOn, true);
      scheduler.allowed = false; // a prompt here would be wrong
      await pump(tester);
      final before = scheduler.requests;

      await tester.tap(find.byKey(const Key('waterSwitch')));
      await tester.pumpAndSettle();

      expect(HiveStorage.get(HiveKeys.waterOn), false);
      expect(scheduler.requests, before);
      expect(find.byKey(const Key('waterStart')), findsNothing);
    });

    page('when notifications are off a banner offers to turn them on', (tester) async {
      scheduler.allowed = false;
      await pump(tester);
      expect(find.textContaining('Notifications are off'), findsOneWidget);

      await tester.tap(find.text('Turn on'));
      await tester.pumpAndSettle();

      expect(scheduler.requests, 1);
      expect(find.textContaining('Notifications are off'), findsNothing);
    });

    page('no banner and no prompt when notifications are already allowed',
        (tester) async {
      await pump(tester);
      expect(find.textContaining('Notifications are off'), findsNothing);
      expect(scheduler.requests, 0);
    });

    page('earlier choices are shown', (tester) async {
      await HiveStorage.put(HiveKeys.waterOn, true);
      await HiveStorage.put(HiveKeys.waterStartMinutes, 9 * 60);
      await HiveStorage.put(HiveKeys.waterIntervalMinutes, 180);
      await pump(tester);
      expect(find.text('From 9:00 AM'), findsOneWidget);
      expect(
          tester.widget<ChoiceChip>(find.byKey(const Key('waterInterval180'))).selected,
          isTrue);
      expect(find.text('4 reminders a day'), findsOneWidget); // 9, 12, 15, 18
    });

    page('choosing a gap saves it, applies it, and updates the count', (tester) async {
      await HiveStorage.put(HiveKeys.waterOn, true);
      await pump(tester);

      await tester.ensureVisible(find.byKey(const Key('waterInterval60')));
      await tester.tap(find.byKey(const Key('waterInterval60')));
      await tester.pumpAndSettle();

      expect(HiveStorage.get(HiveKeys.waterIntervalMinutes), 60);
      expect(scheduler.waterCalls.last.intervalMinutes, 60);
      expect(find.text('10 reminders a day'), findsOneWidget); // capped at ten
    });

    page('a new start time is saved and applied', (tester) async {
      await HiveStorage.put(HiveKeys.waterOn, true);
      await pump(tester);
      tester.platformDispatcher.textScaleFactorTestValue = 1.0;
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('waterStart')));
      await tester.tap(find.byKey(const Key('waterStart')));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.keyboard_outlined));
      await tester.pumpAndSettle();
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), '9');
      await tester.enterText(fields.at(1), '30');
      await tester.pump();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      expect(HiveStorage.get(HiveKeys.waterStartMinutes), 9 * 60 + 30);
      expect(scheduler.waterCalls.last.startMinutes, 9 * 60 + 30);
      expect(find.text('From 9:30 AM'), findsOneWidget);
    });

    page('a start time after the end is refused', (tester) async {
      await HiveStorage.put(HiveKeys.waterOn, true);
      await HiveStorage.put(HiveKeys.waterEndMinutes, 10 * 60);
      await pump(tester);
      tester.platformDispatcher.textScaleFactorTestValue = 1.0;
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('waterStart')));
      await tester.tap(find.byKey(const Key('waterStart')));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.keyboard_outlined));
      await tester.pumpAndSettle();
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), '11'); // 11:xx is after the 10:00 end
      await tester.enterText(fields.at(1), '00');
      await tester.pump();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      expect(HiveStorage.get(HiveKeys.waterStartMinutes), isNot(11 * 60));
      expect(find.text('From 8:00 AM'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5)); // let the alert clear
    });
  });
}
