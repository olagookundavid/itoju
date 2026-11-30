import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

extension EmptyPadding on num {
  SizedBox get sbh => SizedBox(height: toDouble().h);
  SizedBox get sbw => SizedBox(width: toDouble().w);
}

bool isEmailValid(String email) {
  // Define a regex pattern for a valid email address
  const String emailPattern = r'^[\w-]+(\.[\w-]+)*@[\w-]+(\.[\w-]+)+$';
  final RegExp regex = RegExp(emailPattern);
  return regex.hasMatch(email);
}

V? getHighestMapValue<K, V extends num>(Map<K, V> map) {
  if (map.isEmpty) return null;
  return map.values.reduce((curr, next) => curr > next ? curr : next);
}

/// The top of a chart's axis: a little above the highest bar (about 20%, and at
/// least 1), as a whole number. It used to be the highest bar plus 10, which made
/// a single session a tiny bar on a tall chart.
double getHighestListValue(List list) {
  if (list.isEmpty) return 1;
  final top = list.map((e) => (e as num).toDouble()).reduce((a, b) => a > b ? a : b);
  if (top <= 0) return 1;
  final headroom = top * 1.2 > top + 1 ? top * 1.2 : top + 1;
  return headroom.ceilToDouble();
}
