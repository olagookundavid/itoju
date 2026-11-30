import 'package:flutter_test/flutter_test.dart';
import 'package:itoju_mobile/features/analytics/year_for_month.dart';

void main() {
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
