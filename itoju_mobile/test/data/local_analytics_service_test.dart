import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:itoju_mobile/data/analytics/local_analytics_service.dart';
import 'package:itoju_mobile/data/db/app_database.dart';
import 'package:itoju_mobile/data/ids.dart';

void main() {
  late AppDatabase db;
  late LocalAnalyticsService service;
  final fmt = DateFormat('yyyy-MM-dd');

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    service = LocalAnalyticsService(db);
  });

  tearDown(() => db.close());

  group('LocalAnalyticsService 7-day trailing window', () {
    test('includes today and 6 days prior (7 days total), excludes 7 days prior', () async {
      final now = DateTime.now();
      final todayStr = fmt.format(now);
      final sixDaysAgoStr = fmt.format(now.subtract(const Duration(days: 6)));
      final sevenDaysAgoStr = fmt.format(now.subtract(const Duration(days: 7)));

      // Insert bowel movements on today, 6 days ago, and 7 days ago
      await db.into(db.bowelMetrics).insert(BowelMetricsCompanion.insert(
        id: IdMinter.v7(),
        localUpdatedAt: now,
        date: todayStr,
        type: const Value(1),
      ));
      await db.into(db.bowelMetrics).insert(BowelMetricsCompanion.insert(
        id: IdMinter.v7(),
        localUpdatedAt: now,
        date: sixDaysAgoStr,
        type: const Value(2),
      ));
      await db.into(db.bowelMetrics).insert(BowelMetricsCompanion.insert(
        id: IdMinter.v7(),
        localUpdatedAt: now,
        date: sevenDaysAgoStr,
        type: const Value(3),
      ));

      final res = await service.bowel7Days();

      // Count total non-empty entries across buckets
      int totalEntries = 0;
      res.forEach((bucket, list) {
        totalEntries += list.length;
      });

      // Should include today and 6 days ago (2 entries total), but exclude 7 days ago
      expect(totalEntries, 2);
    });
  });

  group('LocalAnalyticsService week-of-month bucketing', () {
    test('correctly buckets January 2027 across year boundary without dropping data', () async {
      final now = DateTime.now();

      // Jan 1, 2027 (Friday) -> Week 1
      await db.into(db.bowelMetrics).insert(BowelMetricsCompanion.insert(
        id: IdMinter.v7(),
        localUpdatedAt: now,
        date: '2027-01-01',
        type: const Value(1),
      ));

      // Jan 4, 2027 (Monday) -> Week 2
      await db.into(db.bowelMetrics).insert(BowelMetricsCompanion.insert(
        id: IdMinter.v7(),
        localUpdatedAt: now,
        date: '2027-01-04',
        type: const Value(2),
      ));

      // Jan 15, 2027 (Friday) -> Week 3
      await db.into(db.bowelMetrics).insert(BowelMetricsCompanion.insert(
        id: IdMinter.v7(),
        localUpdatedAt: now,
        date: '2027-01-15',
        type: const Value(3),
      ));

      // Jan 31, 2027 (Sunday) -> Week 5
      await db.into(db.bowelMetrics).insert(BowelMetricsCompanion.insert(
        id: IdMinter.v7(),
        localUpdatedAt: now,
        date: '2027-01-31',
        type: const Value(4),
      ));

      final res = await service.bowelWeek(1, 2027);

      expect(res['1']!.length, 1);
      expect(res['1']!.first['key'], 1);

      expect(res['2']!.length, 1);
      expect(res['2']!.first['key'], 2);

      expect(res['3']!.length, 1);
      expect(res['3']!.first['key'], 3);

      expect(res['5']!.length, 1);
      expect(res['5']!.first['key'], 4);
    });

    test('clamps 6th calendar week of longer months into week 5', () async {
      final now = DateTime.now();

      // Aug 31, 2026 (Monday) is in calendar week 6 of August 2026 (Aug 1 is Saturday -> Week 1)
      await db.into(db.bowelMetrics).insert(BowelMetricsCompanion.insert(
        id: IdMinter.v7(),
        localUpdatedAt: now,
        date: '2026-08-31',
        type: const Value(5),
      ));

      final res = await service.bowelWeek(8, 2026);

      // Should be clamped into week 5
      expect(res['5']!.length, 1);
      expect(res['5']!.first['key'], 5);
    });
  });

  group('LocalAnalyticsService food chart filter', () {
    Future<void> eat(String date, {List<String> breakfast = const [], List<String> lunch = const []}) =>
        db.into(db.foodMetrics).insert(FoodMetricsCompanion.insert(
              id: IdMinter.v7(),
              localUpdatedAt: DateTime.now(),
              date: date,
              breakfastTags: Value(breakfast),
              lunchTags: Value(lunch),
            ));

    Map<String, int> totals(Map<String, List<Map<String, dynamic>>> res) {
      final out = <String, int>{};
      for (final day in res.values) {
        for (final e in day) {
          out[e['key'] as String] = (out[e['key']] ?? 0) + (e['value'] as int);
        }
      }
      return out;
    }

    test('"General", the default, shows every tag', () async {
      final today = fmt.format(DateTime.now());
      await eat(today, breakfast: ['Dairy', 'Sugar'], lunch: ['Dairy']);

      expect(totals(await service.foodTags7Days('General')), {'Dairy': 2, 'Sugar': 1});
      expect(totals(await service.foodTags7Days(null)), {'Dairy': 2, 'Sugar': 1});
      expect(totals(await service.foodTags7Days('')), {'Dairy': 2, 'Sugar': 1});
    });

    test('a specific tag still narrows the chart to that tag', () async {
      final today = fmt.format(DateTime.now());
      await eat(today, breakfast: ['Dairy', 'Sugar'], lunch: ['Dairy']);

      expect(totals(await service.foodTags7Days('Sugar')), {'Sugar': 1});
    });
  });

  group('LocalAnalyticsService symptom peak (highest severity)', () {
    Future<void> log(String date, double m, double a, double n, {int symptom = 1}) =>
        db.into(db.symptomMetrics).insert(SymptomMetricsCompanion.insert(
              id: IdMinter.v7(),
              localUpdatedAt: DateTime.now(),
              symptomsId: symptom,
              date: date,
              morningSeverity: Value(m),
              afternoonSeverity: Value(a),
              nightSeverity: Value(n),
            ));

    test('a day\'s peak is its worst time of day, not the average of the three', () async {
      final today = fmt.format(DateTime.now());
      await log(today, 0.9, 0, 0);

      final dow = '${DateTime.now().weekday % 7}';
      expect((await service.syms7Days(1))[dow], 0.3, reason: 'average is unchanged');
      expect((await service.syms7Days(1, peak: true))[dow], 0.9);
    });

    test('a week or month bucket shows the worst day in it', () async {
      // Two days in the same week of the same month.
      await log('2026-03-03', 0.2, 0.2, 0.2);
      await log('2026-03-04', 0.1, 0.7, 0.4);

      final week = await service.symsWeek(1, 3, 2026, peak: true);
      expect(week.values.single, 0.7);
      final month = await service.symsMonth(1, 2026, peak: true);
      expect(month['3'], 0.7);
      expect((await service.symsMonth(1, 2026))['3'], closeTo(0.3, 0.01),
          reason: 'the average bar still averages the days');
    });

    test('other symptoms, other years and deleted entries are left out', () async {
      await log('2026-03-03', 0.4, 0, 0);
      await log('2026-03-04', 1.0, 1.0, 1.0, symptom: 2);
      await log('2025-03-03', 1.0, 0, 0);
      final id = IdMinter.v7();
      await db.into(db.symptomMetrics).insert(SymptomMetricsCompanion.insert(
            id: id,
            localUpdatedAt: DateTime.now(),
            symptomsId: 1,
            date: '2026-03-05',
            morningSeverity: const Value(0.95),
            deletedAt: Value(DateTime.now()),
          ));

      expect((await service.symsMonth(1, 2026, peak: true))['3'], 0.4);
    });

    test('a month with nothing logged has no peak', () async {
      expect(await service.symsMonth(1, 2026, peak: true), isEmpty);
    });
  });

  group('LocalAnalyticsService exercise chart', () {
    Future<void> exercise(String date, int times) =>
        db.into(db.exerciseMetrics).insert(ExerciseMetricsCompanion.insert(
              id: IdMinter.v7(),
              localUpdatedAt: DateTime.now(),
              date: date,
              noOfTimes: Value(times),
            ));

    test('an exercise logged without a count still shows, as one session', () async {
      final today = fmt.format(DateTime.now());
      await exercise(today, 0);
      final res = await service.exercise7Days();
      expect(res.values.fold<num>(0, (a, b) => a + b), 1);
    });

    test('a typed count is still used', () async {
      final today = fmt.format(DateTime.now());
      await exercise(today, 3);
      await exercise(today, 0);
      final res = await service.exercise7Days();
      expect(res.values.fold<num>(0, (a, b) => a + b), 4);
    });
  });
}
