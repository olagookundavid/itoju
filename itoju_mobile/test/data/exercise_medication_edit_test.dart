import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:itoju_mobile/data/db/app_database.dart';
import 'package:itoju_mobile/data/models/exercise_model.dart';
import 'package:itoju_mobile/data/models/medication_model.dart';
import 'package:itoju_mobile/data/repositories/exercise_repository.dart';
import 'package:itoju_mobile/data/repositories/medication_repository.dart';
import 'package:itoju_mobile/features/widgets/dates.dart';

void main() {
  late AppDatabase db;
  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  group('calculateTimeDifference', () {
    DateTime t(int h, int m) => DateTime(2026, 5, 1, h, m);

    test('a normal session', () {
      expect(calculateTimeDifference(t(7, 0), t(8, 30)), '01h 30m');
    });
    test('one that ran past midnight is its real length, not 22 hours', () {
      expect(calculateTimeDifference(t(23, 0), t(1, 0)), '02h 00m');
      expect(calculateTimeDifference(t(22, 30), t(0, 15)), '01h 45m');
    });
    test('the same time is no time at all', () {
      expect(calculateTimeDifference(t(9, 0), t(9, 0)), '00h 00m');
    });
    test('missing a time is zero', () {
      expect(calculateTimeDifference(null, t(9, 0)), '00h 00m');
      expect(calculateTimeDifference(t(9, 0), null), '00h 00m');
    });
  });

  group('exercise', () {
    Future<String> logExercise(ExerciseRepository repo) async {
      await repo.create(
          '2026-05-01',
          ExerciseModel(
              name: 'Walkng', tags: const [], noOfTimes: 1, started: '07:00 AM', ended: '07:30 AM'));
      return (await repo.getForDate('2026-05-01')).single.id!;
    }

    test('a typo in the name can be corrected', () async {
      final repo = ExerciseRepository(db);
      final id = await logExercise(repo);
      await repo.update(ExerciseModel(
          id: id, name: '  Walking ', tags: const [], noOfTimes: 1, started: '07:00 AM', ended: '07:30 AM'));
      expect((await repo.getForDate('2026-05-01')).single.name, 'Walking');
    });

    test('an update that does not mention the name leaves it alone', () async {
      final repo = ExerciseRepository(db);
      final id = await logExercise(repo);
      await repo.update(ExerciseModel(
          id: id, tags: const [], noOfTimes: 2, started: '08:00 AM', ended: '08:30 AM'));
      final e = (await repo.getForDate('2026-05-01')).single;
      expect(e.name, 'Walkng');
      expect(e.noOfTimes, 2);
    });

    test('a blank name never wipes the name', () async {
      final repo = ExerciseRepository(db);
      final id = await logExercise(repo);
      await repo.update(ExerciseModel(
          id: id, name: '   ', tags: const [], noOfTimes: 1, started: '', ended: ''));
      expect((await repo.getForDate('2026-05-01')).single.name, 'Walkng');
    });
  });

  group('medication', () {
    test('name and dose can be corrected after saving, and it stays pending for sync',
        () async {
      final repo = MedicationRepository(db);
      await repo.create(
          '2026-05-01',
          MedicationModel(
              id: null, name: 'Metformn', dosage: 50, metric: 'mg', quantity: 1, time: '08:00 AM'));
      final saved = (await repo.getForDate('2026-05-01')).single;
      await db.customStatement("UPDATE medication_metrics SET sync_state = 'synced'");

      await repo.update(MedicationModel(
          id: saved.id,
          name: 'Metformin',
          dosage: 500,
          metric: saved.metric,
          quantity: saved.quantity,
          time: saved.time));

      final fixed = (await repo.getForDate('2026-05-01')).single;
      expect([fixed.name, fixed.dosage, fixed.metric], ['Metformin', 500, 'mg']);
      final row = await db.select(db.medicationMetrics).getSingle();
      expect(row.syncState, 'pending');
    });
  });
}
