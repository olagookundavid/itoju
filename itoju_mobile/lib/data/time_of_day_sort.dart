/// Putting a day's entries in the order they happened.
///
/// Entries keep their time as text ("08:05 AM"). They used to be listed by when
/// they were last edited, so correcting a morning entry sent it to the top and
/// the day never read in order.
library;

final RegExp _clock = RegExp(r'(\d{1,2}):(\d{2})\s*([AaPp])?[Mm]?');

/// Minutes after midnight for "08:05 AM", "8:05 pm" or "20:05" (a narrow
/// no-break space before AM/PM, which newer phones add, is fine). Null when
/// there is no time to read.
int? minutesOfDay(String? text) {
  if (text == null) return null;
  final m = _clock.firstMatch(text);
  if (m == null) return null;
  var h = int.parse(m.group(1)!);
  final min = int.parse(m.group(2)!);
  if (min > 59 || h > 23) return null;
  final half = m.group(3)?.toLowerCase();
  if (half != null) {
    if (h < 1 || h > 12) return null;
    h = h % 12 + (half == 'p' ? 12 : 0);
  }
  return h * 60 + min;
}

/// [items] earliest first. Items without a readable time go last, and items with
/// the same time keep the order they came in.
List<T> sortByTime<T>(List<T> items, String? Function(T item) timeOf) {
  final indexed = [for (var i = 0; i < items.length; i++) (i, items[i])];
  indexed.sort((a, b) {
    final ma = minutesOfDay(timeOf(a.$2)) ?? 1 << 30;
    final mb = minutesOfDay(timeOf(b.$2)) ?? 1 << 30;
    return ma != mb ? ma.compareTo(mb) : a.$1.compareTo(b.$1);
  });
  return [for (final e in indexed) e.$2];
}
