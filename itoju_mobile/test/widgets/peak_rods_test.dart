import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:itoju_mobile/features/analytics/notifiers/7_days_chart_notifier/syms_7_day_chart_notifier.dart';
import 'package:itoju_mobile/features/analytics/notifiers/month_chart_notifier/syms_month_chart_notifier.dart';
import 'package:itoju_mobile/features/analytics/notifiers/week_charts_notifier/syms_week_chart_notifier.dart';
import 'package:itoju_mobile/features/analytics/widgets/peak_rods.dart';

void main() {
  BarChartGroupData bars(int x, double avg) => BarChartGroupData(
      x: x, barRods: [BarChartRodData(toY: avg, color: kAverageBarColor)]);

  group('withPeakRods', () {
    test('adds a second, differently coloured bar to every group', () {
      final out = withPeakRods(
          [bars(0, 3), bars(1, 5)], {'1': 9, '2': 6}, (g) => '${g.x + 1}');

      expect(out, hasLength(2));
      for (final g in out) {
        expect(g.barRods, hasLength(2));
        expect(g.barRods[0].color, kAverageBarColor);
        expect(g.barRods[1].color, kPeakBarColor);
      }
      expect(out[0].barRods.map((r) => r.toY), [3, 9]);
      expect(out[1].barRods.map((r) => r.toY), [5, 6]);
    });

    test('a bucket with no peak gets a bar of zero, not an error', () {
      final out = withPeakRods([bars(0, 3)], const {}, (g) => '${g.x}');
      expect(out.single.barRods[1].toY, 0);
    });

    test('keeps the average bar untouched', () {
      final out = withPeakRods([bars(4, 2.5)], {'5': 8}, (g) => '${g.x + 1}');
      expect(out.single.x, 4);
      expect(out.single.barRods.first.toY, 2.5);
    });
  });

  group('symptom chart models carry the peak on the 0-10 scale', () {
    test('7 days', () {
      final m = Syms7ChartModel.fromMap({'1': 0.3}, peak: {'1': 0.9});
      expect(m.mon, closeTo(3, 1e-9));
      expect(m.peak['1'], closeTo(9, 1e-9));
    });

    test('weeks', () {
      final m = SymsWeekChartModel.fromMap({'2': 0.5}, peak: {'2': 0.8});
      expect(m.week2, closeTo(5, 1e-9));
      expect(m.peak['2'], closeTo(8, 1e-9));
    });

    test('months', () {
      final m = SymsMonthChartModel.fromMap({'12': 0.1}, peak: {'12': 0.4});
      expect(m.dec, closeTo(1, 1e-9));
      expect(m.peak['12'], closeTo(4, 1e-9));
    });

    test('without a peak the models behave as before', () {
      expect(Syms7ChartModel.fromMap({'0': 0.2}).peak, isEmpty);
      expect(SymsWeekChartModel.fromMap({}).peak, isEmpty);
      expect(SymsMonthChartModel.fromMap({}).peak, isEmpty);
    });
  });

  testWidgets('the legend names both bars', (tester) async {
    await tester.pumpWidget(ScreenUtilInit(
      designSize: const Size(375, 812),
      builder: (_, __) =>
          const MaterialApp(home: Scaffold(body: SeverityLegend())),
    ));
    expect(find.text('Average'), findsOneWidget);
    expect(find.text('Highest'), findsOneWidget);
  });
}
