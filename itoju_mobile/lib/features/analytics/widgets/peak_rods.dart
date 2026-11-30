import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:itoju_mobile/core/colors/colors.dart';

/// The two colours of a symptom chart: the average severity and the highest.
const Color kAverageBarColor = Color(0xffE34131);
const Color kPeakBarColor = AppColors.primaryColorPurple;

/// Adds the "highest" bar beside the average bar of every group. [peak] is the
/// highest severity per bucket on the chart's 0-10 scale, and [bucketOf] says
/// which bucket a group shows.
List<BarChartGroupData> withPeakRods(
  List<BarChartGroupData> groups,
  Map<String, num> peak,
  String Function(BarChartGroupData group) bucketOf,
) {
  return [
    for (final g in groups)
      g.copyWith(
        barsSpace: 2,
        barRods: [
          ...g.barRods,
          BarChartRodData(
            toY: (peak[bucketOf(g)] ?? 0).toDouble(),
            color: kPeakBarColor,
          ),
        ],
      ),
  ];
}

/// What the two bars mean.
class SeverityLegend extends StatelessWidget {
  const SeverityLegend({super.key});

  Widget _item(Color color, String label) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3)),
        ),
        const SizedBox(width: 6),
        Text(label,
            style: TextStyle(
                fontSize: 12.sp,
                fontWeight: FontWeight.w500,
                color: AppColors.primaryColorPurple)),
      ]);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: 8.h),
      child: Wrap(
        spacing: 16.w,
        runSpacing: 4.h,
        children: [
          _item(kAverageBarColor, 'Average'),
          _item(kPeakBarColor, 'Highest'),
        ],
      ),
    );
  }
}
