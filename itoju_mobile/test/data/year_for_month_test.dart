import 'package:flutter_test/flutter_test.dart';
import 'package:itoju_mobile/features/analytics/year_for_month.dart';

void main() {
  weekLabelTests();

  test('a month that has not come round yet this year means last year\'s', () {
    final january = DateTime(2027, 1, 15);
    expect(yearForMonth(12, january), 2026, reason: 'the December just gone');
    expect(yearForMonth(6, january), 2026);
    expect(yearForMonth(1, january), 2027, reason: 'the current month is this year');
  });

  test('a month already passed this year is this year', () {
    final november = DateTime(2026, 11, 25);
    expect(yearForMonth(1, november), 2026);
    expect(yearForMonth(10, november), 2026);
    expect(yearForMonth(11, november), 2026);
  });

  test('later in the year than now is still last year', () {
    expect(yearForMonth(12, DateTime(2026, 11, 25)), 2025);
  });
}

void weekLabelTests() {
  group('weekBucketLabel', () {
    test('November 2026: week 1 is just the 1st, the last week runs to the 30th', () {
      // Nov 1 2026 is a Sunday, so the week holding it has one November day.
      expect(
          [for (var b = 1; b <= 5; b++) weekBucketLabel(b, 11, 2026)],
          ['1', '2-8', '9-15', '16-22', '23-30']);
    });
    test('a month that starts on a Monday starts a full first week', () {
      // June 2026 starts on a Monday.
      expect([for (var b = 1; b <= 5; b++) weekBucketLabel(b, 6, 2026)],
          ['1-7', '8-14', '15-21', '22-28', '29-30']);
    });
    test('a short month has fewer weeks, and nothing is invented', () {
      // February 2027: Mon 1 to Sun 28, exactly four weeks.
      expect(weekBucketLabel(4, 2, 2027), '22-28');
      expect(weekBucketLabel(5, 2, 2027), '');
    });
    test('the last bucket takes in a sixth calendar week', () {
      // March 2026 starts on a Sunday: weeks hold 1 | 2-8 | 9-15 | 16-22 | 23-31.
      expect(weekBucketLabel(5, 3, 2026), '23-31');
    });
  });
}
