import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:itoju_mobile/core/colors/colors.dart';

/// True when nothing is drawn: every bar is zero and has nothing stacked in it.
bool isChartEmpty(BarChartData data) {
  for (final group in data.barGroups) {
    for (final rod in group.barRods) {
      if (rod.toY > 0) return false;
      if (rod.rodStackItems.any((s) => s.toY > s.fromY)) return false;
    }
  }
  return true;
}

/// A bar chart that says so when there is nothing in it, instead of showing an
/// empty yellow box with axes and no explanation (a new person, or a period with
/// nothing logged). Same arguments as [BarChart].
class BarChartOrEmpty extends StatelessWidget {
  const BarChartOrEmpty(
    this.data, {
    super.key,
    this.duration = const Duration(milliseconds: 150),
    this.curve = Curves.linear,
  });

  final BarChartData data;
  final Duration duration;
  final Curve curve;

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.center,
      children: [
        BarChart(data, duration: duration, curve: curve),
        if (isChartEmpty(data))
          IgnorePointer(
            child: Container(
              key: const Key('chartEmpty'),
              padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 8.h),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.85),
                borderRadius: BorderRadius.circular(10.r),
              ),
              child: Text('Nothing logged in this period yet',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: 12.sp,
                      fontWeight: FontWeight.w600,
                      color: AppColors.primaryColorPurple)),
            ),
          ),
      ],
    );
  }
}

/// A left-axis label for a count or a 0-10 scale: whole numbers only, so the
/// axis never reads 2.5 sessions.
Widget wholeNumberTitle(double value, TitleMeta meta) {
  if (value != value.roundToDouble()) return const SizedBox.shrink();
  return SideTitleWidget(
    meta: meta,
    child: Text(value.toInt().toString(),
        style: TextStyle(fontSize: 12.sp, color: AppColors.textGrey)),
  );
}
