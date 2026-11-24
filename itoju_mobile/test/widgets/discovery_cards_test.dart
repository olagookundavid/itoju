import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:itoju_mobile/core/Storage/storage_class.dart';
import 'package:itoju_mobile/data/account_service.dart';
import 'package:itoju_mobile/data/db/app_database.dart';
import 'package:itoju_mobile/data/providers.dart';
import 'package:itoju_mobile/data/reminder_schedule.dart' show MedReminderModel;
import 'package:itoju_mobile/data/repositories/reminder_repository.dart';
import 'package:itoju_mobile/data/repositories/tracked_metrics_repository.dart';
import 'package:itoju_mobile/features/dashboard/widgets/discovery_cards.dart';
import 'package:itoju_mobile/features/metrics/pages/blood_pressure.dart';
import 'package:itoju_mobile/features/metrics/pages/medication_reminders.dart';
import 'package:itoju_mobile/features/settings/pages/daily_checkins.dart';
import 'package:itoju_mobile/features/settings/pages/water_reminders.dart';
import 'package:itoju_mobile/services/reminder_coordinator.dart';
import 'package:toastification/toastification.dart';

import '../helpers/fake_scheduler.dart';

class _FakeAccount extends AccountService {
  @override
  Future<String> deterministicNamespaceId() async => 'acct';
}

void main() {
  late AppDatabase db;
  late FakeScheduler scheduler;

  setUpAll(() async => Hive.openBox(HiveKeys.appBox, bytes: Uint8List(0)));
  tearDownAll(() => Hive.close());

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    scheduler = FakeScheduler();
    for (final k in [
      HiveKeys.nudgeMorningOn,
      HiveKeys.nudgeEveningOn,
      HiveKeys.waterOn,
      HiveKeys.waterCardSeen,
      HiveKeys.spotlightLastAt,
      HiveKeys.spotlightLastFeature,
    ]) {
      await HiveStorage.delete(k);
    }
  });
  tearDown(() => db.close());

  Future<void> pump(WidgetTester tester, Widget card) async {
    tester.view.physicalSize = const Size(1125, 2436);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 0.55;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        accountServiceProvider.overrideWithValue(_FakeAccount()),
        reminderSchedulerProvider.overrideWithValue(scheduler),
      ],
      child: ScreenUtilInit(
        designSize: const Size(375, 812),
        builder: (_, __) => ToastificationWrapper(
          child: MaterialApp(
            home: Scaffold(body: SingleChildScrollView(child: card)),
          ),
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

  int daysAgoMs(int days) =>
      DateTime.now().subtract(Duration(days: days)).millisecondsSinceEpoch;

  group('Water card', () {
    page('asks if they are drinking enough, and offers to set up reminders',
        (tester) async {
      await pump(tester, const WaterCard());
      expect(find.text('New: water reminders'), findsOneWidget);
      expect(find.textContaining('Are you drinking enough water?'), findsOneWidget);
      expect(find.byKey(const Key('waterCardSetUp')), findsOneWidget);
    });

    page('is not shown when water reminders are already on', (tester) async {
      await HiveStorage.put(HiveKeys.waterOn, true);
      await pump(tester, const WaterCard());
      expect(find.text('New: water reminders'), findsNothing);
    });

    page('stays hidden once seen', (tester) async {
      await HiveStorage.put(HiveKeys.waterCardSeen, true);
      await pump(tester, const WaterCard());
      expect(find.text('New: water reminders'), findsNothing);
    });

    page('dismissing hides it for good', (tester) async {
      await pump(tester, const WaterCard());
      await tester.tap(find.byKey(const Key('waterCardDismiss')));
      await tester.pumpAndSettle();
      expect(find.text('New: water reminders'), findsNothing);
      expect(HiveStorage.get(HiveKeys.waterCardSeen), true);
      expect(waterCardWaiting(), isFalse);
    });

    page('the button opens the water setting and the card goes away', (tester) async {
      await pump(tester, const WaterCard());
      await tester.tap(find.byKey(const Key('waterCardSetUp')));
      await tester.pumpAndSettle();
      expect(find.byType(WaterRemindersPage), findsOneWidget);
      expect(HiveStorage.get(HiveKeys.waterCardSeen), true);
    });
  });

  group('Feature spotlight card', () {
    page('the first time it only starts the 30-day clock and shows nothing',
        (tester) async {
      await pump(tester, const FeatureSpotlightCard());
      expect(find.byKey(const Key('spotlightCard')), findsNothing);
      expect(HiveStorage.get(HiveKeys.spotlightLastAt), isA<int>());
    });

    page('shows nothing before 30 days are up', (tester) async {
      await HiveStorage.put(HiveKeys.waterCardSeen, true);
      await HiveStorage.put(HiveKeys.spotlightLastAt, daysAgoMs(10));
      await pump(tester, const FeatureSpotlightCard());
      expect(find.byKey(const Key('spotlightCard')), findsNothing);
    });

    page('after 30 days it offers a feature not yet used', (tester) async {
      await HiveStorage.put(HiveKeys.waterCardSeen, true);
      await HiveStorage.put(HiveKeys.spotlightLastAt, daysAgoMs(31));
      await pump(tester, const FeatureSpotlightCard());
      expect(find.byKey(const Key('spotlightCard')), findsOneWidget);
      expect(find.text('Have you tried water reminders?'), findsOneWidget);
    });

    page('never offers water reminders that are already on', (tester) async {
      await HiveStorage.put(HiveKeys.waterOn, true);
      await HiveStorage.put(HiveKeys.spotlightLastAt, daysAgoMs(31));
      await pump(tester, const FeatureSpotlightCard());
      // Check-ins are on by default, so the next one is medication reminders.
      expect(find.text('Have you tried medication reminders?'), findsOneWidget);
    });

    page('leaves water to its own card while that is still waiting', (tester) async {
      await HiveStorage.put(HiveKeys.spotlightLastAt, daysAgoMs(31));
      await pump(tester, const FeatureSpotlightCard());
      expect(find.text('Have you tried water reminders?'), findsNothing);
      expect(find.text('Have you tried medication reminders?'), findsOneWidget);
    });

    page('offers check-ins when both are switched off', (tester) async {
      await HiveStorage.put(HiveKeys.waterCardSeen, true);
      await HiveStorage.put(HiveKeys.waterOn, true);
      await HiveStorage.put(HiveKeys.nudgeMorningOn, false);
      await HiveStorage.put(HiveKeys.nudgeEveningOn, false);
      await HiveStorage.put(HiveKeys.spotlightLastAt, daysAgoMs(31));
      await pump(tester, const FeatureSpotlightCard());
      expect(find.text('Have you tried daily check-ins?'), findsOneWidget);
    });

    page('skips medication reminders once there is one', (tester) async {
      await ReminderRepository(db).save(MedReminderModel(
          id: null,
          name: 'Metformin',
          dosage: 500,
          unit: 'mg',
          quantity: 1,
          days: 127,
          times: const ['08:00'],
          enabled: true));
      await HiveStorage.put(HiveKeys.waterOn, true);
      await HiveStorage.put(HiveKeys.spotlightLastAt, daysAgoMs(31));
      await pump(tester, const FeatureSpotlightCard());
      expect(find.text('Have you tried blood pressure tracking?'), findsOneWidget);
    });

    page('shows nothing when everything is in use', (tester) async {
      await ReminderRepository(db).save(MedReminderModel(
          id: null,
          name: 'Metformin',
          dosage: 500,
          unit: 'mg',
          quantity: 1,
          days: 127,
          times: const ['08:00'],
          enabled: true));
      final tracked = TrackedMetricsRepository(db, _FakeAccount());
      final bp = (await tracked.getCatalog()).firstWhere((m) => m.name == 'Blood Pressure');
      await tracked.add(bp.id!);
      await HiveStorage.put(HiveKeys.waterOn, true);
      await HiveStorage.put(HiveKeys.spotlightLastAt, daysAgoMs(90));
      await pump(tester, const FeatureSpotlightCard());
      expect(find.byKey(const Key('spotlightCard')), findsNothing);
    });

    page('dismissing hides it, restarts the clock and moves on next time',
        (tester) async {
      await HiveStorage.put(HiveKeys.waterOn, true);
      await HiveStorage.put(HiveKeys.spotlightLastAt, daysAgoMs(31));
      await pump(tester, const FeatureSpotlightCard());
      await tester.tap(find.byKey(const Key('spotlightDismiss')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('spotlightCard')), findsNothing);
      final stamped = HiveStorage.get(HiveKeys.spotlightLastAt) as int;
      expect(DateTime.now().millisecondsSinceEpoch - stamped, lessThan(60 * 1000));
      expect(HiveStorage.get(HiveKeys.spotlightLastFeature), 'medReminders');
    });

    page('the next one is a different feature', (tester) async {
      await HiveStorage.put(HiveKeys.waterOn, true);
      await HiveStorage.put(HiveKeys.spotlightLastAt, daysAgoMs(31));
      await HiveStorage.put(HiveKeys.spotlightLastFeature, 'medReminders');
      await pump(tester, const FeatureSpotlightCard());
      expect(find.text('Have you tried blood pressure tracking?'), findsOneWidget);
    });

    page('acting on medication reminders opens them and restarts the clock',
        (tester) async {
      await HiveStorage.put(HiveKeys.waterOn, true);
      await HiveStorage.put(HiveKeys.spotlightLastAt, daysAgoMs(31));
      await pump(tester, const FeatureSpotlightCard());
      await tester.tap(find.byKey(const Key('spotlightAct')));
      await tester.pumpAndSettle();

      expect(find.byType(MedicationRemindersPage), findsOneWidget);
      final stamped = HiveStorage.get(HiveKeys.spotlightLastAt) as int;
      expect(DateTime.now().millisecondsSinceEpoch - stamped, lessThan(60 * 1000));
    });

    page('acting on water opens its setting and hushes the water card', (tester) async {
      await HiveStorage.put(HiveKeys.waterCardSeen, true);
      await HiveStorage.put(HiveKeys.spotlightLastAt, daysAgoMs(31));
      await pump(tester, const FeatureSpotlightCard());
      await tester.tap(find.byKey(const Key('spotlightAct')));
      await tester.pumpAndSettle();
      expect(find.byType(WaterRemindersPage), findsOneWidget);
    });

    page('acting on check-ins opens them', (tester) async {
      await HiveStorage.put(HiveKeys.waterCardSeen, true);
      await HiveStorage.put(HiveKeys.waterOn, true);
      await HiveStorage.put(HiveKeys.nudgeMorningOn, false);
      await HiveStorage.put(HiveKeys.nudgeEveningOn, false);
      await HiveStorage.put(HiveKeys.spotlightLastAt, daysAgoMs(31));
      await pump(tester, const FeatureSpotlightCard());
      await tester.tap(find.byKey(const Key('spotlightAct')));
      await tester.pumpAndSettle();
      expect(find.byType(DailyCheckinsPage), findsOneWidget);
    });

    page('acting on blood pressure starts tracking it and opens it', (tester) async {
      await ReminderRepository(db).save(MedReminderModel(
          id: null,
          name: 'Metformin',
          dosage: 500,
          unit: 'mg',
          quantity: 1,
          days: 127,
          times: const ['08:00'],
          enabled: true));
      await HiveStorage.put(HiveKeys.waterOn, true);
      await HiveStorage.put(HiveKeys.spotlightLastAt, daysAgoMs(31));
      await pump(tester, const FeatureSpotlightCard());
      await tester.tap(find.byKey(const Key('spotlightAct')));
      await tester.pumpAndSettle();

      expect(find.byType(BloodPressurePage), findsOneWidget);
      final selected = await TrackedMetricsRepository(db, _FakeAccount()).getSelected();
      expect(selected.map((m) => m.name), contains('Blood Pressure'));
    });
  });
}
