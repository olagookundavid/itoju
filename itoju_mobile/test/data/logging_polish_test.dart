import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:itoju_mobile/data/db/app_database.dart';
import 'package:itoju_mobile/data/models/bowel_model.dart';
import 'package:itoju_mobile/data/repositories/bowel_repository.dart';
import 'package:itoju_mobile/data/time_of_day_sort.dart';
import 'package:itoju_mobile/data/urine_quantity.dart';

void main() {
  group('minutesOfDay', () {
    test('reads 12-hour times', () {
      expect(minutesOfDay('08:05 AM'), 8 * 60 + 5);
      expect(minutesOfDay('8:05 pm'), 20 * 60 + 5);
      expect(minutesOfDay('12:00 AM'), 0);
      expect(minutesOfDay('12:30 PM'), 12 * 60 + 30);
      expect(minutesOfDay('11:59 PM'), 23 * 60 + 59);
    });
    test('reads 24-hour times and the narrow no-break space newer phones add', () {
      expect(minutesOfDay('20:05'), 20 * 60 + 5);
      expect(minutesOfDay('08:05 PM'), 20 * 60 + 5);
    });
    test('gives null for nothing it can read', () {
      expect(minutesOfDay(null), isNull);
      expect(minutesOfDay(''), isNull);
      expect(minutesOfDay('--'), isNull);
      expect(minutesOfDay('25:00'), isNull);
      expect(minutesOfDay('13:00 PM'), isNull);
    });
  });

  group('sortByTime', () {
    test('earliest first, regardless of the order they come in', () {
      expect(sortByTime(['09:00 PM', '07:30 AM', '12:15 PM'], (s) => s),
          ['07:30 AM', '12:15 PM', '09:00 PM']);
    });
    test('no time goes last; equal times keep their order', () {
      expect(sortByTime(['', '10:00 AM', 'b 10:00 AM', 'a 10:00 AM'], (s) => s),
          ['10:00 AM', 'b 10:00 AM', 'a 10:00 AM', '']);
    });
    test('does not change the list it is given', () {
      final input = ['9:00 PM', '7:00 AM'];
      sortByTime(input, (s) => s);
      expect(input, ['9:00 PM', '7:00 AM']);
    });
  });

  test('a day\'s entries come back in time order, even after an earlier one is edited',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = BowelRepository(db);
    for (final t in ['08:00 PM', '07:00 AM', '12:00 PM']) {
      await repo.create('2026-05-01', BowelModel(time: t, tags: const [], type: 3, pain: 0));
    }
    // Edit the morning one last: it used to jump to the top of the list.
    final morning = (await repo.getForDate('2026-05-01')).first;
    await repo.update(BowelModel(
        id: morning.id, time: '07:00 AM', tags: const ['edited'], type: 4, pain: 0));

    final times = (await repo.getForDate('2026-05-01')).map((m) => m.time).toList();
    expect(times, ['07:00 AM', '12:00 PM', '08:00 PM']);
  });

  group('urine quantity box', () {
    test('starts empty when no amount was given, instead of "0.0"', () {
      expect(quantityText(0), '');
    });
    test('shows an amount without a stray ".0"', () {
      expect(quantityText(250), '250');
      expect(quantityText(250.5), '250.5');
    });
    test('reads whole numbers, decimals and comma decimals', () {
      expect(quantityFromText('250'), 250);
      expect(quantityFromText('250.5'), 250.5);
      expect(quantityFromText('250,5'), 250.5);
    });
    test('a half-typed number never saves as 0', () {
      expect(quantityFromText('50.'), 50);
    });
    test('nothing, or junk, is "not given"', () {
      expect(quantityFromText(''), 0);
      expect(quantityFromText('abc'), 0);
      expect(quantityFromText('-5'), 0);
    });
    test('never more than the 999.99 the server holds', () {
      expect(quantityFromText('5000'), 999.99);
    });
  });
}
