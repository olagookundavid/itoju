/// The year to read when the Month tab is set to [month] (1-12).
///
/// The tab only offers month names, so a month later in the year than today can
/// only mean last year's: in January, picking "December" shows the December just
/// gone, not an empty one eleven months away.
int yearForMonth(int month, DateTime now) => month > now.month ? now.year - 1 : now.year;

/// The dates a "Week N" bar on the Month tab covers, e.g. "2-8", or "23-30" for
/// the last one. Weeks run Monday to Sunday and week 1 is the one holding the 1st,
/// so it can be a single day; anything after week 4 is folded into week 5. This
/// mirrors how the chart numbers are bucketed.
String weekBucketLabel(int bucket, int month, int year) {
  final firstOfMonth = DateTime.utc(year, month, 1);
  final lastOfMonth = DateTime.utc(year, month + 1, 0);
  final firstMonday = firstOfMonth.subtract(Duration(days: firstOfMonth.weekday - 1));
  var start = firstMonday.add(Duration(days: (bucket - 1) * 7));
  var end = bucket >= 5 ? lastOfMonth : start.add(const Duration(days: 6));
  if (start.isBefore(firstOfMonth)) start = firstOfMonth;
  if (end.isAfter(lastOfMonth)) end = lastOfMonth;
  if (start.isAfter(lastOfMonth)) return '';
  return start.day == end.day ? '${start.day}' : '${start.day}-${end.day}';
}
