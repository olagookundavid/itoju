import 'dart:ui' show DartPluginRegistrant, IsolateNameServer;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../data/daily_nudges.dart';
import '../data/db/app_database.dart';
import '../data/reminder_actions.dart';
import '../data/reminder_schedule.dart';
import '../data/water_reminders.dart';

const String kReminderChannelId = 'med_reminders';
const String kNudgeChannelId = 'daily_checkins';
const String kWaterChannelId = 'water_reminders';
const String kReminderCategory = 'medReminder';
const String kActionTaken = 'taken';

/// Name the main isolate registers so a notification's background isolate can tell
/// it that "Mark as taken" wrote to the database.
const String kReminderPortName = 'itoju_reminder_events';

/// The part of local notifications the rest of the app depends on. The real
/// implementation wraps flutter_local_notifications; tests substitute a fake.
abstract class ReminderScheduler {
  /// Called with the reminder id when "Mark as taken" is pressed while the app's
  /// own isolate handles the response.
  Future<void> Function(String reminderId)? onTaken;

  Future<void> init();
  Future<bool> notificationsAllowed();

  /// Shows the system permission prompt (Android 13+, iOS). True if granted.
  Future<bool> requestPermission();

  /// Whether reminders can fire at the exact minute. Android 12+ needs the
  /// "Alarms & reminders" permission (off by default on 14+); without it they
  /// still fire, a few minutes late. Always true where there is no such limit.
  Future<bool> exactAllowed();

  /// Opens the system "Alarms & reminders" screen for this app. The answer is
  /// only known when the person comes back, so re-check [exactAllowed] on resume.
  Future<void> requestExact();

  /// Replaces every scheduled reminder notification with the ones for
  /// [reminders]. Idempotent: calling it again with the same data changes nothing.
  Future<void> reschedule(List<MedReminderModel> reminders, {required bool hideNames});

  /// Replaces the scheduled daily check-ins (good morning / evening nudge) with
  /// the plan for the next few days; see planNudges. Touches only check-in
  /// notifications, never medication reminders.
  Future<void> rescheduleNudges({
    required NudgePrefs prefs,
    required bool trackedToday,
    required int streak,
  });

  /// Replaces the scheduled water reminders with the ones for [prefs] (none when
  /// off). Touches only water notifications.
  Future<void> rescheduleWater({required WaterPrefs prefs});

  /// Shows a check-in style notification right now, so the person can see for
  /// themselves that notifications reach them on this phone.
  Future<void> showTestNote();
}

class LocalReminderScheduler implements ReminderScheduler {
  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;

  @override
  Future<void> Function(String reminderId)? onTaken;

  @override
  Future<void> init() async {
    if (_ready) return;
    tzdata.initializeTimeZones();
    await _applyDeviceTimezone();
    await _plugin.initialize(
      InitializationSettings(
        android: const AndroidInitializationSettings('ic_stat_reminder'),
        iOS: DarwinInitializationSettings(
          // Permission is asked for explicitly, when the person sets up a reminder.
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
          notificationCategories: [
            DarwinNotificationCategory(
              kReminderCategory,
              actions: [DarwinNotificationAction.plain(kActionTaken, 'Mark as taken')],
            ),
          ],
        ),
      ),
      onDidReceiveNotificationResponse: _onResponse,
      onDidReceiveBackgroundNotificationResponse: reminderBackgroundResponse,
    );
    await _plugin
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(const AndroidNotificationChannel(
          kReminderChannelId,
          'Medication reminders',
          description: 'Reminders to take your medication',
          importance: Importance.high,
        ));
    await _plugin
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(const AndroidNotificationChannel(
          kNudgeChannelId,
          'Daily check-ins',
          description: 'A good-morning note, and an evening nudge on days nothing is logged',
          importance: Importance.defaultImportance,
        ));
    await _plugin
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(const AndroidNotificationChannel(
          kWaterChannelId,
          'Water reminders',
          description: 'Gentle reminders to drink water through the day',
          importance: Importance.defaultImportance,
        ));
    _ready = true;
  }

  /// Points tz.local at the device's zone. Re-run before each reschedule so a
  /// person who travels (or whose clock rules change) isn't left on the zone the
  /// app happened to start in.
  Future<void> _applyDeviceTimezone() async {
    try {
      final name = await FlutterTimezone.getLocalTimezone();
      if (tz.local.name != name) tz.setLocalLocation(tz.getLocation(name));
    } catch (e) {
      // Without the device timezone, reminders would fire at the wrong hour.
      // Keep the last known zone and log; this is rare (unknown/legacy zone id).
      debugPrint('Reminders: could not read the device timezone ($e)');
    }
  }

  void _onResponse(NotificationResponse r) {
    // A plain tap just opens the app (through the normal app-lock flow): never
    // navigate from here, or a tap could bypass the lock screen.
    final id = reminderIdFromPayload(r.payload);
    if (r.actionId == kActionTaken && id != null) onTaken?.call(id);
  }

  @override
  Future<bool> notificationsAllowed() async {
    final android = _plugin
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    if (android != null) return await android.areNotificationsEnabled() ?? false;
    final ios = _plugin
        .resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
    if (ios != null) return (await ios.checkPermissions())?.isEnabled ?? false;
    return false;
  }

  @override
  Future<bool> requestPermission() async {
    final android = _plugin
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    if (android != null) return await android.requestNotificationsPermission() ?? false;
    final ios = _plugin
        .resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
    if (ios != null) {
      return await ios.requestPermissions(alert: true, badge: false, sound: true) ?? false;
    }
    return false;
  }

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

  @override
  Future<bool> exactAllowed() async {
    final android = _android;
    if (android == null) return true; // iOS delivers on time; no such permission
    return await android.canScheduleExactNotifications() ?? false;
  }

  @override
  Future<void> requestExact() async {
    await _android?.requestExactAlarmsPermission();
  }

  @override
  Future<void> reschedule(List<MedReminderModel> reminders, {required bool hideNames}) async {
    await _applyDeviceTimezone();
    final zone = tz.local.name;
    final exact = _android != null && await exactAllowed();
    final byId = {
      for (final r in reminders)
        if (r.id != null) r.id!: r
    };
    final slots = buildSlots(reminders);
    final ids = notificationIds(slots);
    final desired = [
      for (final slot in slots)
        () {
          final text = reminderTexts(byId[slot.reminderId]!, hideNames: hideNames);
          return (
            slot: slot,
            note: ScheduledNote(
                ids[slot]!, text.title, text.body, slotPayload(slot, zone, exact: exact)),
          );
        }()
    ];
    // Daily check-ins share the plugin but are managed separately: leaving them
    // out here is what stops a reminder refresh from cancelling them.
    final pending = (await _plugin.pendingNotificationRequests())
        .where((p) => !isReservedId(p.id))
        .map((p) => ScheduledNote(p.id, p.title, p.body, p.payload))
        .toList();

    // Touch only what changed: cancelling an id also clears that notification
    // from the tray, so a blanket cancel on every launch would wipe reminders the
    // person hasn't acted on yet.
    final plan = planReschedule([for (final d in desired) d.note], pending);
    for (final id in plan.cancel) {
      await _plugin.cancel(id);
    }
    final now = tz.TZDateTime.now(tz.local);
    final changed = {for (final n in plan.schedule) n.id};
    for (final d in desired) {
      if (!changed.contains(d.note.id)) continue;
      final when = nextWeekly(now, d.slot.weekday, d.slot.hour, d.slot.minute);
      try {
        await _schedule(d.note, when, exact: exact);
      } on PlatformException {
        if (!exact) rethrow;
        // The permission was taken away between the check and now: schedule it
        // inexact rather than lose it. Its payload still says exact, so the next
        // refresh (exact no longer allowed) reschedules it consistently.
        await _schedule(d.note, when, exact: false);
      }
    }
  }

  @override
  Future<void> rescheduleNudges({
    required NudgePrefs prefs,
    required bool trackedToday,
    required int streak,
  }) async {
    await _applyDeviceTimezone();
    final notes = planNudges(
      now: tz.TZDateTime.now(tz.local),
      prefs: prefs,
      trackedToday: trackedToday,
      streak: streak,
    );
    final byId = {for (final n in notes) n.id: n};
    final pending = (await _plugin.pendingNotificationRequests())
        .where((p) => isNudgeId(p.id))
        .map((p) => ScheduledNote(p.id, p.title, p.body, p.payload))
        .toList();

    // As with reminders: cancelling an id also clears it from the tray, so only
    // touch what changed (this runs on every launch and every log).
    final plan = planReschedule(
        [for (final n in notes) ScheduledNote(n.id, n.title, n.body, n.payload)],
        pending);
    for (final id in plan.cancel) {
      await _plugin.cancel(id);
    }
    for (final changed in plan.schedule) {
      final n = byId[changed.id]!;
      await _plugin.zonedSchedule(
        n.id,
        n.title,
        n.body,
        n.when,
        _nudgeDetails,
        payload: n.payload,
        // Inexact on purpose: a few minutes' drift doesn't matter for a friendly
        // note, and it needs no "Alarms & reminders" permission.
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
      );
    }
    await _clearStaleNudges(trackedToday: trackedToday);
  }

  /// Takes down check-ins already delivered that no longer apply: yesterday's
  /// notes, and tonight's nudge after the person logged something. Best effort.
  Future<void> _clearStaleNudges({required bool trackedToday}) async {
    try {
      final active = await _plugin.getActiveNotifications();
      final stale = staleNudgeIds(
        [for (final a in active) if (a.id != null) a.id!],
        today: tz.TZDateTime.now(tz.local),
        trackedToday: trackedToday,
      );
      for (final id in stale) {
        await _plugin.cancel(id);
      }
    } catch (e) {
      debugPrint('Check-ins: could not tidy the notification tray ($e)');
    }
  }

  @override
  Future<void> showTestNote() => _plugin.show(
        kTestNoteId,
        'Your check-in notes are working',
        'This is how they will look. You can turn them off any time in Settings.',
        _nudgeDetails,
        payload: '$kNudgePayloadTag|test',
      );

  @override
  Future<void> rescheduleWater({required WaterPrefs prefs}) async {
    await _applyDeviceTimezone();
    final notes = planWater(prefs, tz.local.name);
    final byId = {for (final n in notes) n.id: n};
    final pending = (await _plugin.pendingNotificationRequests())
        .where((p) => isWaterId(p.id))
        .map((p) => ScheduledNote(p.id, p.title, p.body, p.payload))
        .toList();

    // As elsewhere: only touch what changed, since cancelling an id also clears
    // the notification from the tray.
    final plan = planReschedule(
        [for (final n in notes) ScheduledNote(n.id, n.title, n.body, n.payload)],
        pending);
    for (final id in plan.cancel) {
      await _plugin.cancel(id);
    }
    final now = tz.TZDateTime.now(tz.local);
    for (final changed in plan.schedule) {
      final n = byId[changed.id]!;
      await _plugin.zonedSchedule(
        n.id,
        n.title,
        n.body,
        nextDaily(now, n.hour, n.minute),
        _waterDetails,
        payload: n.payload,
        // Inexact on purpose, like the check-ins: a few minutes' drift is fine.
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
        // Repeats every day at this time, with no need for the app to run again.
        matchDateTimeComponents: DateTimeComponents.time,
      );
    }
  }

  static const _waterDetails = NotificationDetails(
    android: AndroidNotificationDetails(
      kWaterChannelId,
      'Water reminders',
      channelDescription: 'Gentle reminders to drink water through the day',
      importance: Importance.defaultImportance,
      priority: Priority.defaultPriority,
      category: AndroidNotificationCategory.recommendation,
    ),
    iOS: DarwinNotificationDetails(),
  );

  static const _nudgeDetails = NotificationDetails(
    android: AndroidNotificationDetails(
      kNudgeChannelId,
      'Daily check-ins',
      channelDescription: 'A good-morning note, and an evening nudge on days nothing is logged',
      importance: Importance.defaultImportance,
      priority: Priority.defaultPriority,
      category: AndroidNotificationCategory.recommendation,
    ),
    iOS: DarwinNotificationDetails(),
  );

  Future<void> _schedule(ScheduledNote note, tz.TZDateTime when, {required bool exact}) =>
      _plugin.zonedSchedule(
        note.id,
        note.title,
        note.body,
        when,
        _details,
        payload: note.payload,
        // Exact when the person has allowed "Alarms & reminders": on time, even in
        // Doze. Otherwise inexact, which Android may deliver several minutes late.
        androidScheduleMode: exact
            ? AndroidScheduleMode.exactAllowWhileIdle
            : AndroidScheduleMode.inexactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
        matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime,
      );

  static const _details = NotificationDetails(
    android: AndroidNotificationDetails(
      kReminderChannelId,
      'Medication reminders',
      channelDescription: 'Reminders to take your medication',
      importance: Importance.high,
      priority: Priority.high,
      category: AndroidNotificationCategory.reminder,
      // Hide the content when the phone is locked and the person has chosen
      // to keep sensitive notification content private.
      visibility: NotificationVisibility.private,
      actions: [
        AndroidNotificationAction(kActionTaken, 'Mark as taken',
            cancelNotification: true, showsUserInterface: false),
      ],
    ),
    iOS: DarwinNotificationDetails(categoryIdentifier: kReminderCategory),
  );
}

/// Runs in a separate background isolate (the app may not be running at all) when
/// "Mark as taken" is pressed on Android, so it can only use what an isolate with
/// no Riverpod container has: it opens the database itself, writes, and pings the
/// main isolate if there is one.
@pragma('vm:entry-point')
Future<void> reminderBackgroundResponse(NotificationResponse r) async {
  final id = reminderIdFromPayload(r.payload);
  if (r.actionId != kActionTaken || id == null) return;
  DartPluginRegistrant.ensureInitialized();
  final db = AppDatabase();
  try {
    await ReminderActions.markTaken(db, id);
  } finally {
    await db.close();
  }
  IsolateNameServer.lookupPortByName(kReminderPortName)?.send(id);
}
