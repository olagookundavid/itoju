/// Water reminders: a gentle nudge to drink through the day, between a start and
/// an end time the person picks. Pure Dart, so it is unit-testable.
///
/// Unlike the evening check-in these don't depend on anything the person logs,
/// so each one is a notification that simply repeats every day at its time. That
/// keeps working however long the app stays closed, and keeps the number of
/// scheduled notifications small.
library;

import 'reminder_schedule.dart' show formatHhmm, kWaterIdBase, kWaterIdCount;

/// A payload that marks a notification as a water reminder (a tap just opens the app).
const String kWaterPayloadTag = 'water';

bool isWaterPayload(String? payload) =>
    payload != null && payload.startsWith('$kWaterPayloadTag|');

/// The most reminders in one day, however wide the window and short the gap, so
/// nobody ends up buried in notifications.
const int kWaterMaxPerDay = 10;

/// The gaps on offer, in minutes.
const List<int> kWaterIntervals = [60, 120, 180, 240];

/// Off until the person switches it on: it is the one check-in they didn't ask
/// us to start sending.
class WaterPrefs {
  const WaterPrefs({
    this.on = false,
    this.startMinutes = 8 * 60,
    this.endMinutes = 20 * 60,
    this.intervalMinutes = 120,
  });

  final bool on;

  /// Minutes after midnight, local. The first and last reminder of the day.
  final int startMinutes;
  final int endMinutes;
  final int intervalMinutes;

  static const defaults = WaterPrefs();

  WaterPrefs copyWith({bool? on, int? startMinutes, int? endMinutes, int? intervalMinutes}) =>
      WaterPrefs(
        on: on ?? this.on,
        startMinutes: startMinutes ?? this.startMinutes,
        endMinutes: endMinutes ?? this.endMinutes,
        intervalMinutes: intervalMinutes ?? this.intervalMinutes,
      );

  @override
  bool operator ==(Object other) =>
      other is WaterPrefs &&
      other.on == on &&
      other.startMinutes == startMinutes &&
      other.endMinutes == endMinutes &&
      other.intervalMinutes == intervalMinutes;

  @override
  int get hashCode => Object.hash(on, startMinutes, endMinutes, intervalMinutes);
}

/// "Every hour" / "Every 2 hours".
String waterIntervalLabel(int minutes) {
  if (minutes == 60) return 'Every hour';
  if (minutes % 60 == 0) return 'Every ${minutes ~/ 60} hours';
  return 'Every $minutes min';
}

/// Short, kind and free of anything about health, so they are safe on a locked
/// screen. Each reminder time of the day has its own, so the day reads as a
/// sequence rather than one note repeated.
const List<({String title, String body})> kWaterMessages = [
  (title: 'Water break', body: 'A glass of water would do you good right now.'),
  (title: 'Sip, sip', body: 'Take a moment and have some water.'),
  (title: 'Stay hydrated', body: 'Your body will thank you for a drink of water.'),
  (title: 'Water time', body: 'Pause for a few sips. You deserve the break.'),
  (title: 'A little reminder', body: 'Have you had some water lately? Go and top up.'),
  (title: 'Drink up', body: 'Fill your glass and take a slow, easy sip.'),
  (title: 'Water check-in', body: 'Keep it flowing. A glass of water, please.'),
  (title: 'Take a sip', body: 'Small sips through the day add up.'),
  (title: 'Hydration time', body: 'A cool glass of water is calling.'),
  (title: 'Water, friend', body: 'Look after yourself with a drink of water.'),
];

class WaterNote {
  const WaterNote({
    required this.id,
    required this.minutes,
    required this.title,
    required this.body,
    required this.payload,
  });

  final int id;

  /// Minutes after midnight the notification repeats at, every day.
  final int minutes;
  final String title;
  final String body;
  final String payload;

  int get hour => minutes ~/ 60;
  int get minute => minutes % 60;
}

/// The times of day to remind, from the start to the end (inclusive) every
/// interval, at most [kWaterMaxPerDay]. Empty when off or the window is
/// backwards. The first one carries the start time itself.
List<int> waterTimes(WaterPrefs p) {
  if (!p.on) return const [];
  final start = p.startMinutes.clamp(0, 24 * 60 - 1);
  final end = p.endMinutes.clamp(0, 24 * 60 - 1);
  final step = p.intervalMinutes < 30 ? 30 : p.intervalMinutes;
  if (end < start) return const [];
  return [
    for (var m = start; m <= end && (m - start) ~/ step < kWaterMaxPerDay; m += step) m,
  ];
}

/// Every water reminder to have scheduled for [prefs]. [zone] is the timezone
/// name: it is part of the payload, so travelling to another zone reschedules
/// them at the right local time.
List<WaterNote> planWater(WaterPrefs prefs, String zone) {
  final times = waterTimes(prefs);
  return [
    for (var i = 0; i < times.length && i < kWaterIdCount; i++)
      WaterNote(
        id: kWaterIdBase + i,
        minutes: times[i],
        title: kWaterMessages[i % kWaterMessages.length].title,
        body: kWaterMessages[i % kWaterMessages.length].body,
        payload: '$kWaterPayloadTag|${formatHhmm(times[i] ~/ 60, times[i] % 60)}|$zone',
      ),
  ];
}
