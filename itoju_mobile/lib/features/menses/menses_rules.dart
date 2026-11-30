/// Said when someone tries to log a period or its details for a day that has not
/// happened yet.
const String kFutureDayMessage =
    "You can't log a period for a day that hasn't happened yet.";

/// Whether [isoDate] ('yyyy-MM-dd') is after today. Today itself is fine.
bool isFutureDay(String isoDate, DateTime now) {
  final d = DateTime.tryParse(isoDate);
  if (d == null) return false;
  final today = DateTime(now.year, now.month, now.day);
  return DateTime(d.year, d.month, d.day).isAfter(today);
}
