import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:itoju_mobile/core/helpers/utils.dart';
import 'package:itoju_mobile/features/analytics/widgets/bar_chart_or_empty.dart';

BarChartData _data(List<double> values) => BarChartData(barGroups: [
      for (var i = 0; i < values.length; i++)
        BarChartGroupData(x: i, barRods: [BarChartRodData(toY: values[i])])
    ]);

void main() {
  group('isChartEmpty', () {
    test('all bars at zero is empty', () => expect(isChartEmpty(_data([0, 0, 0])), isTrue));
    test('any bar makes it not empty', () => expect(isChartEmpty(_data([0, 2, 0])), isFalse));
    test('no bars at all is empty', () => expect(isChartEmpty(_data([])), isTrue));
    test('a stacked bar with something stacked is not empty', () {
      final data = BarChartData(barGroups: [
        BarChartGroupData(x: 0, barRods: [
          BarChartRodData(toY: 0, rodStackItems: [BarChartRodStackItem(0, 3, Colors.red)])
        ])
      ]);
      expect(isChartEmpty(data), isFalse);
    });
  });

  group('getHighestListValue', () {
    test('about 20% headroom, whole numbers', () {
      expect(getHighestListValue([3, 5, 2]), 6);
      expect(getHighestListValue([10]), 12);
      expect(getHighestListValue([40]), 48);
    });
    test('a single session is not a tiny bar on a tall chart', () {
      expect(getHighestListValue([1]), 2);
    });
    test('nothing gives a small axis, not zero or an error', () {
      expect(getHighestListValue([]), 1);
      expect(getHighestListValue([0, 0]), 1);
    });
  });

  Future<void> pump(WidgetTester tester, BarChartData data) async {
    tester.view.physicalSize = const Size(1125, 2436);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ScreenUtilInit(
      designSize: const Size(375, 812),
      builder: (_, __) => MaterialApp(
          home: Scaffold(
              body: SizedBox(height: 300, child: BarChartOrEmpty(data)))),
    ));
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('an empty chart says nothing was logged', (tester) async {
    await pump(tester, _data([0, 0, 0]));
    expect(find.text('Nothing logged in this period yet'), findsOneWidget);
  });

  testWidgets('a chart with data has no such message', (tester) async {
    await pump(tester, _data([0, 4, 0]));
    expect(find.byKey(const Key('chartEmpty')), findsNothing);
    expect(find.byType(BarChart), findsOneWidget);
  });
}
