import 'package:flutter_test/flutter_test.dart';
import 'package:itoju_mobile/data/reminder_schedule.dart';
import 'package:itoju_mobile/data/water_reminders.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

void main() {
  setUpAll(tzdata.initializeTimeZones);

  const on = WaterPrefs(on: true);

  group('the schedule', () {
    test('is off by default', () {
      expect(WaterPrefs.defaults.on, isFalse);
      expect(waterTimes(WaterPrefs.defaults), isEmpty);
      expect(planWater(WaterPrefs.defaults, 'Africa/Lagos'), isEmpty);
    });

    test('runs from the start to the end, every interval', () {
      // 8:00 to 20:00 every 2 hours.
      expect(waterTimes(on), [for (var h = 8; h <= 20; h += 2) h * 60]);
      expect(
          waterTimes(const WaterPrefs(on: true, startMinutes: 9 * 60, endMinutes: 12 * 60, intervalMinutes: 60)),
          [9 * 60, 10 * 60, 11 * 60, 12 * 60]);
    });

    test('the end time is included only when it falls on an interval', () {
      final t = waterTimes(
          const WaterPrefs(on: true, startMinutes: 8 * 60, endMinutes: 11 * 60, intervalMinutes: 120));
      expect(t, [8 * 60, 10 * 60]);
    });

    test('never more than ten a day, however short the gap', () {
      final t = waterTimes(
          const WaterPrefs(on: true, startMinutes: 6 * 60, endMinutes: 23 * 60, intervalMinutes: 60));
      expect(t, hasLength(kWaterMaxPerDay));
      expect(t.first, 6 * 60);
    });

    test('a window that runs backwards gives nothing', () {
      expect(
          waterTimes(const WaterPrefs(on: true, startMinutes: 20 * 60, endMinutes: 8 * 60)), isEmpty);
    });

    test('a start equal to the end gives one reminder', () {
      expect(
          waterTimes(const WaterPrefs(on: true, startMinutes: 12 * 60, endMinutes: 12 * 60)),
          [12 * 60]);
    });

    test('a silly interval is held to half an hour', () {
      final t = waterTimes(const WaterPrefs(
          on: true, startMinutes: 8 * 60, endMinutes: 9 * 60, intervalMinutes: 1));
      expect(t, [8 * 60, 8 * 60 + 30, 9 * 60]);
    });

    test('every interval offered gives a sensible day', () {
      for (final m in kWaterIntervals) {
        final t = waterTimes(WaterPrefs(on: true, intervalMinutes: m));
        expect(t, isNotEmpty, reason: '$m');
        expect(t.length, lessThanOrEqualTo(kWaterMaxPerDay), reason: '$m');
      }
    });
  });

  group('the notifications', () {
    test('ids are unique, in their own block, and clear of check-ins and medication', () {
      final notes = planWater(
          const WaterPrefs(on: true, startMinutes: 6 * 60, endMinutes: 23 * 60, intervalMinutes: 60),
          'Africa/Lagos');
      final ids = notes.map((n) => n.id).toList();
      expect(ids.toSet(), hasLength(ids.length));
      expect(ids.every(isWaterId), isTrue);
      expect(ids.any(isNudgeId), isFalse);
      expect(isWaterId(kWaterIdBase - 1), isFalse);
      expect(isWaterId(kWaterIdBase + kWaterIdCount), isFalse);
      expect(isReservedId(kNudgeIdBase), isTrue);
      expect(isReservedId(kWaterIdBase), isTrue);

      // Medication reminders step over both blocks, whatever their hash was.
      final slots = [
        for (var i = 0; i < 2000; i++) ReminderSlot('rem-$i', 1 + i % 7, 8, 0),
      ];
      expect(notificationIds(slots).values.any(isReservedId), isFalse);
    });

    test('the same time keeps the same id and words, so it is left alone', () {
      final a = planWater(on, 'Africa/Lagos');
      final b = planWater(on, 'Africa/Lagos');
      for (var i = 0; i < a.length; i++) {
        expect(b[i].id, a[i].id);
        expect(b[i].title, a[i].title);
        expect(b[i].body, a[i].body);
        expect(b[i].payload, a[i].payload);
      }
    });

    test('a new time or zone changes the payload so it is rescheduled', () {
      final base = planWater(on, 'Africa/Lagos').first;
      final later = planWater(on.copyWith(startMinutes: 9 * 60), 'Africa/Lagos').first;
      final elsewhere = planWater(on, 'Europe/London').first;
      expect(isWaterPayload(base.payload), isTrue);
      expect(later.payload, isNot(base.payload));
      expect(elsewhere.payload, isNot(base.payload));
      expect(isWaterPayload('nudge|morning|x'), isFalse);
      expect(isWaterPayload(null), isFalse);
    });

    test('each time of the day reads differently', () {
      final notes = planWater(on, 'Africa/Lagos');
      expect({for (final n in notes) n.body}, hasLength(notes.length));
    });

    test('the words are kind, short and say nothing about health', () {
      expect({for (final m in kWaterMessages) m.body}, hasLength(kWaterMessages.length));
      expect(kWaterMessages.length, greaterThanOrEqualTo(kWaterMaxPerDay));
      for (final m in kWaterMessages) {
        expect(m.title.trim(), isNotEmpty);
        expect(m.title.length, lessThanOrEqualTo(40), reason: m.title);
        expect(m.body.length, lessThanOrEqualTo(130), reason: m.body);
        final text = '${m.title} ${m.body}'.toLowerCase();
        for (final word in ['period', 'bp ', 'blood pressure', 'diagnos', 'pain', 'symptom', 'medic', 'kidney', 'bladder']) {
          expect(text, isNot(contains(word)), reason: m.body);
        }
      }
    });

    test('hour and minute come from the time', () {
      final n = planWater(
          const WaterPrefs(on: true, startMinutes: 8 * 60 + 30, endMinutes: 8 * 60 + 30), 'Africa/Lagos')
          .single;
      expect((n.hour, n.minute), (8, 30));
    });
  });

  group('the next time it fires', () {
    late tz.Location lagos;
    setUp(() => lagos = tz.getLocation('Africa/Lagos'));

    test('later today when the time has not come', () {
      final now = tz.TZDateTime(lagos, 2026, 11, 24, 9, 0);
      expect(nextDaily(now, 10, 0), tz.TZDateTime(lagos, 2026, 11, 24, 10, 0));
    });

    test('tomorrow when it has passed, or is right now', () {
      final now = tz.TZDateTime(lagos, 2026, 11, 24, 10, 0);
      expect(nextDaily(now, 10, 0), tz.TZDateTime(lagos, 2026, 11, 25, 10, 0));
      expect(nextDaily(now, 8, 0), tz.TZDateTime(lagos, 2026, 11, 25, 8, 0));
    });

    test('rolls over month ends', () {
      final now = tz.TZDateTime(lagos, 2026, 11, 30, 21, 0);
      expect(nextDaily(now, 8, 0), tz.TZDateTime(lagos, 2026, 12, 1, 8, 0));
    });

    test('keeps the local hour across a clock change', () {
      final ny = tz.getLocation('America/New_York'); // DST ends 1 Nov 2026
      final now = tz.TZDateTime(ny, 2026, 10, 31, 23, 0);
      final next = nextDaily(now, 8, 0);
      expect((next.day, next.hour), (1, 8));
    });
  });
}
