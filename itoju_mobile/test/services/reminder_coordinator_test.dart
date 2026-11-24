import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:itoju_mobile/data/daily_nudges.dart';
import 'package:itoju_mobile/data/db/app_database.dart';
import 'package:itoju_mobile/data/models/medication_model.dart';
import 'package:itoju_mobile/data/reminder_schedule.dart';
import 'package:itoju_mobile/data/water_reminders.dart';
import 'package:itoju_mobile/data/repositories/medication_repository.dart';
import 'package:itoju_mobile/data/repositories/reminder_repository.dart';
import 'package:itoju_mobile/services/reminder_coordinator.dart';

import '../helpers/fake_scheduler.dart';

MedReminderModel draft(String name,
        {List<String> times = const ['08:00'], bool enabled = true}) =>
    MedReminderModel(
        id: null, name: name, dosage: 500, times: times, enabled: enabled);

Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 80));

void main() {
  late AppDatabase db;
  late ReminderRepository repo;
  late FakeScheduler scheduler;
  late ReminderCoordinator coordinator;
  var hideNames = false;
  var dataChanged = 0;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    repo = ReminderRepository(db);
    scheduler = FakeScheduler();
    hideNames = false;
    dataChanged = 0;
    coordinator = ReminderCoordinator(
      scheduler: scheduler,
      repository: repo,
      db: db,
      hideNames: () => hideNames,
      onDataChanged: () => dataChanged++,
      debounce: const Duration(milliseconds: 10),
      listenForBackgroundEvents: false,
    );
  });
  tearDown(() async {
    coordinator.dispose();
    await db.close();
  });

  test(
      'start initialises the scheduler once and schedules what is already saved',
      () async {
    await repo.save(draft('Metformin'));
    await coordinator.start();
    await coordinator.start(); // idempotent
    await settle();

    expect(scheduler.inits, 1);
    expect(scheduler.calls, isNotEmpty);
    expect(scheduler.calls.last.reminders.map((r) => r.name), ['Metformin']);
  });

  test('adding, editing and switching off a reminder each reschedule',
      () async {
    await coordinator.start();
    await settle();
    final before = scheduler.calls.length;

    final id = await repo.save(draft('Metformin'));
    await settle();
    expect(scheduler.calls.length, greaterThan(before));
    expect(scheduler.calls.last.reminders.map((r) => r.name), ['Metformin']);

    await repo
        .save((await repo.getById(id))!.copyWith(times: ['07:00', '19:00']));
    await settle();
    expect(scheduler.calls.last.reminders.single.times, ['07:00', '19:00']);

    await repo.setEnabled(id, false);
    await settle();
    // The scheduler is handed the reminder as disabled; it builds no slots for it.
    expect(buildSlots(scheduler.calls.last.reminders), isEmpty);

    await repo.delete(id);
    await settle();
    expect(scheduler.calls.last.reminders, isEmpty);
  });

  test('nothing is scheduled while notifications are not allowed', () async {
    scheduler.allowed = false;
    await repo.save(draft('Metformin'));
    await coordinator.start();
    await settle();

    expect(scheduler.calls, isEmpty);
    expect(scheduler.requests, 0,
        reason: 'starting up never pops a permission prompt');
  });

  test('enableNotifications asks for permission, then schedules', () async {
    scheduler.allowed = false;
    await repo.save(draft('Metformin'));
    await coordinator.start();
    await settle();

    expect(await coordinator.enableNotifications(), isTrue);
    expect(scheduler.requests, 1);
    expect(scheduler.calls.last.reminders.map((r) => r.name), ['Metformin']);
  });

  test('a refused permission schedules nothing and reports it', () async {
    scheduler.allowed = false;
    scheduler.grantOnRequest = false;
    await repo.save(draft('Metformin'));
    await coordinator.start();

    expect(await coordinator.enableNotifications(), isFalse);
    await settle();
    expect(scheduler.calls, isEmpty);
  });

  test('already-granted permission is not asked for again', () async {
    await coordinator.start();
    expect(await coordinator.enableNotifications(), isTrue);
    expect(scheduler.requests, 0);
  });

  test('the privacy setting is passed through at schedule time', () async {
    await repo.save(draft('Metformin'));
    await coordinator.start();
    await settle();
    expect(scheduler.calls.last.hideNames, isFalse);

    hideNames = true;
    await coordinator.refresh();
    expect(scheduler.calls.last.hideNames, isTrue);
  });

  test('overlapping refreshes never run at the same time', () async {
    scheduler.work = const Duration(milliseconds: 30);
    await repo.save(draft('Metformin'));
    await coordinator.start();
    await Future.wait(
        [coordinator.refresh(), coordinator.refresh(), coordinator.refresh()]);
    expect(scheduler.maxRunning, 1);
  });

  test('a failing scheduler does not break later refreshes', () async {
    await coordinator.start();
    await settle();
    scheduler.allowed = true;
    final failing = _ThrowOnce(scheduler);
    final c2 = ReminderCoordinator(
      scheduler: failing,
      repository: repo,
      db: db,
      hideNames: () => false,
      onDataChanged: () {},
      debounce: const Duration(milliseconds: 10),
      listenForBackgroundEvents: false,
    );
    addTearDown(c2.dispose);
    await c2.start();
    await settle();
    await c2.refresh();
    expect(failing.attempts, greaterThanOrEqualTo(2));
    expect(failing.succeeded, greaterThanOrEqualTo(1));
  });

  group('daily check-ins', () {
    String isoDay(DateTime d) =>
        '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    final now = DateTime.now();
    final today = isoDay(now);
    final yesterday = isoDay(DateTime(now.year, now.month, now.day - 1));
    final twoDaysAgo = isoDay(DateTime(now.year, now.month, now.day - 2));

    Future<void> logMed(String date) => MedicationRepository(db).create(
        date,
        MedicationModel(
            id: null, time: '', metric: 'mg', name: 'Iron', dosage: 65, quantity: 1));

    test('with nothing logged they are scheduled for an unlogged day', () async {
      await coordinator.start();
      await settle();

      expect(scheduler.nudgeCalls, isNotEmpty);
      final call = scheduler.nudgeCalls.last;
      expect(call.trackedToday, isFalse);
      expect(call.streak, 0);
      expect(call.prefs.morningOn && call.prefs.eveningOn, isTrue,
          reason: 'both are on by default');
    });

    test('logging something tells the scheduler today is tracked', () async {
      await coordinator.start();
      await settle();
      expect(scheduler.nudgeCalls.last.trackedToday, isFalse);

      await logMed(today); // what makes tonight's nudge unnecessary
      await settle();
      expect(scheduler.nudgeCalls.last.trackedToday, isTrue);
    });

    test('deleting that entry brings tonight\'s nudge back', () async {
      await logMed(today);
      await coordinator.start();
      await settle();
      expect(scheduler.nudgeCalls.last.trackedToday, isTrue);

      final row = (await MedicationRepository(db).getForDate(today)).single;
      await MedicationRepository(db).delete(row.id!);
      await settle();
      expect(scheduler.nudgeCalls.last.trackedToday, isFalse);
    });

    test('the streak is handed over so the evening note can use it', () async {
      await logMed(twoDaysAgo);
      await logMed(yesterday);
      await coordinator.start();
      await settle();

      final call = scheduler.nudgeCalls.last;
      expect(call.trackedToday, isFalse);
      expect(call.streak, 2, reason: 'alive through yesterday');
    });

    test('a mood or a period entry alone counts as having tracked', () async {
      await coordinator.start();
      await settle();

      await db.into(db.smileyEntries).insert(SmileyEntriesCompanion.insert(
          id: 's1', localUpdatedAt: now, smileyId: 3, grantedAt: now));
      await settle();
      expect(scheduler.nudgeCalls.last.trackedToday, isTrue);

      await db.delete(db.smileyEntries).go();
      await settle();
      expect(scheduler.nudgeCalls.last.trackedToday, isFalse);

      await db.into(db.cycleDays).insert(CycleDaysCompanion.insert(
          id: 'c1', localUpdatedAt: now, cycleId: 'cy', date: today));
      await settle();
      expect(scheduler.nudgeCalls.last.trackedToday, isTrue);
    });

    test('a deleted entry does not count', () async {
      await logMed(today);
      final row = (await MedicationRepository(db).getForDate(today)).single;
      await MedicationRepository(db).delete(row.id!);
      await coordinator.start();
      await settle();
      expect(scheduler.nudgeCalls.last.trackedToday, isFalse);
    });

    test('an entry for another day does not count as today', () async {
      await logMed(yesterday);
      await coordinator.start();
      await settle();
      expect(scheduler.nudgeCalls.last.trackedToday, isFalse);
    });

    test('nothing is scheduled until notifications are allowed', () async {
      scheduler.allowed = false;
      await coordinator.start();
      await settle();
      expect(scheduler.nudgeCalls, isEmpty);

      await coordinator.enableNotifications();
      expect(scheduler.nudgeCalls, isNotEmpty);
    });

    test('the person\'s choices are read at schedule time', () async {
      var prefs = const NudgePrefs(eveningOn: false);
      final c = ReminderCoordinator(
        scheduler: scheduler,
        repository: repo,
        db: db,
        hideNames: () => false,
        nudgePrefs: () => prefs,
        onDataChanged: () {},
        debounce: const Duration(milliseconds: 10),
        listenForBackgroundEvents: false,
      );
      addTearDown(c.dispose);
      await c.start();
      await settle();
      expect(scheduler.nudgeCalls.last.prefs.eveningOn, isFalse);

      prefs = const NudgePrefs(morningOn: false, eveningMinutes: 20 * 60);
      await c.refresh();
      expect(scheduler.nudgeCalls.last.prefs.morningOn, isFalse);
      expect(scheduler.nudgeCalls.last.prefs.eveningMinutes, 20 * 60);
    });

    test('a failing reminder refresh does not stop the check-ins', () async {
      final failing = _ThrowOnce(scheduler);
      final c = ReminderCoordinator(
        scheduler: failing,
        repository: repo,
        db: db,
        hideNames: () => false,
        onDataChanged: () {},
        debounce: const Duration(milliseconds: 10),
        listenForBackgroundEvents: false,
      );
      addTearDown(c.dispose);
      await c.start();
      await settle();
      expect(failing.attempts, greaterThanOrEqualTo(1));
      expect(failing.nudgeCalls, isNotEmpty);
    });
  });

  group('test note', () {
    test('is sent straight away when notifications are allowed', () async {
      expect(await coordinator.sendTestNote(), isTrue);
      expect(scheduler.testNotes, 1);
      expect(scheduler.requests, 0);
    });

    test('asks for permission first, and schedules once it is given', () async {
      scheduler.allowed = false;
      expect(await coordinator.sendTestNote(), isTrue);
      expect(scheduler.requests, 1);
      expect(scheduler.testNotes, 1);
      expect(scheduler.nudgeCalls, isNotEmpty, reason: 'check-ins are scheduled too');
    });

    test('is not sent when the person refuses', () async {
      scheduler.allowed = false;
      scheduler.grantOnRequest = false;
      expect(await coordinator.sendTestNote(), isFalse);
      expect(scheduler.testNotes, 0);
    });
  });

  group('water reminders', () {
    ReminderCoordinator withWater(FakeScheduler sched, WaterPrefs Function() prefs) {
      final c = ReminderCoordinator(
        scheduler: sched,
        repository: repo,
        db: db,
        hideNames: () => false,
        waterPrefs: prefs,
        onDataChanged: () {},
        debounce: const Duration(milliseconds: 10),
        listenForBackgroundEvents: false,
      );
      addTearDown(c.dispose);
      return c;
    }

    test('they are off until the person switches them on', () async {
      await coordinator.start();
      await settle();
      expect(scheduler.waterCalls, isNotEmpty);
      expect(scheduler.waterCalls.last.on, isFalse);
    });

    test('the person\'s choices are read at schedule time', () async {
      var prefs = const WaterPrefs(on: true, intervalMinutes: 180);
      final c = withWater(scheduler, () => prefs);
      await c.start();
      await settle();
      expect(scheduler.waterCalls.last.on, isTrue);
      expect(scheduler.waterCalls.last.intervalMinutes, 180);

      prefs = const WaterPrefs(on: false);
      await c.refresh();
      expect(scheduler.waterCalls.last.on, isFalse);
    });

    test('nothing is scheduled until notifications are allowed', () async {
      scheduler.allowed = false;
      final c = withWater(scheduler, () => const WaterPrefs(on: true));
      await c.start();
      await settle();
      expect(scheduler.waterCalls, isEmpty);

      await c.enableNotifications();
      expect(scheduler.waterCalls, isNotEmpty);
    });

    test('logging something does not disturb them', () async {
      final c = withWater(scheduler, () => const WaterPrefs(on: true));
      await c.start();
      await settle();
      final before = scheduler.waterCalls.last;
      await MedicationRepository(db).create(
          '2026-01-01',
          MedicationModel(
              id: null, time: '', metric: 'mg', name: 'Iron', dosage: 65, quantity: 1));
      await settle();
      expect(scheduler.waterCalls.last, before);
    });

    test('a failing water schedule does not stop reminders or check-ins', () async {
      final failing = _WaterFails(scheduler);
      final c = withWater(failing, () => const WaterPrefs(on: true));
      await repo.save(draft('Metformin'));
      await c.start();
      await settle();
      expect(failing.waterAttempts, greaterThanOrEqualTo(1));
      expect(failing.calls, isNotEmpty);
      expect(failing.nudgeCalls, isNotEmpty);
    });
  });

  group('Mark as taken', () {
    test('logs the medication and tells the app to refresh', () async {
      final id = await repo.save(draft('Metformin'));
      await coordinator.start();

      await scheduler.onTaken!(id);

      final logged = await db.select(db.medicationMetrics).get();
      expect(logged.map((m) => m.name), ['Metformin']);
      expect(dataChanged, 1);
    });

    test('a reminder deleted since is ignored', () async {
      final id = await repo.save(draft('Metformin'));
      await repo.delete(id);
      await coordinator.start();

      await scheduler.onTaken!(id);

      expect(await db.select(db.medicationMetrics).get(), isEmpty);
      expect(dataChanged, 0);
    });
  });
}

class _ThrowOnce extends FakeScheduler {
  _ThrowOnce(FakeScheduler base) {
    allowed = base.allowed;
  }
  int attempts = 0, succeeded = 0;

  @override
  Future<void> reschedule(List<MedReminderModel> reminders,
      {required bool hideNames}) async {
    attempts++;
    if (attempts == 1) throw StateError('plugin hiccup');
    succeeded++;
  }
}

class _WaterFails extends FakeScheduler {
  _WaterFails(FakeScheduler base) {
    allowed = base.allowed;
  }
  int waterAttempts = 0;

  @override
  Future<void> rescheduleWater({required WaterPrefs prefs}) async {
    waterAttempts++;
    throw StateError('plugin hiccup');
  }
}
