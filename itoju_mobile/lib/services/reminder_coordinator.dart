import 'dart:async';
import 'dart:isolate';
import 'dart:ui' show IsolateNameServer;

import 'package:drift/drift.dart' show TableUpdate, TableUpdateQuery;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/Storage/storage_class.dart';
import '../data/daily_nudges.dart';
import '../data/db/app_database.dart';
import '../data/reminder_actions.dart';
import '../data/water_reminders.dart';
import '../data/repositories/reminder_repository.dart';
import '../data/repositories/tracking_activity.dart';
import '../data/providers.dart';
import '../features/home/notifer/metrics_status_notifier.dart';
import '../features/settings/notifier/points_notifier.dart';
import 'reminder_scheduler.dart';

/// The person's check-in choices from Settings (unset = the defaults, all on).
NudgePrefs nudgePrefsFromStorage() {
  const d = NudgePrefs.defaults;
  int minutes(String key, int fallback) {
    final v = HiveStorage.get(key);
    return v is int && v >= 0 && v < 24 * 60 ? v : fallback;
  }

  return NudgePrefs(
    morningOn: HiveStorage.get(HiveKeys.nudgeMorningOn) != false,
    morningMinutes: minutes(HiveKeys.nudgeMorningMinutes, d.morningMinutes),
    eveningOn: HiveStorage.get(HiveKeys.nudgeEveningOn) != false,
    eveningMinutes: minutes(HiveKeys.nudgeEveningMinutes, d.eveningMinutes),
  );
}

/// The person's water-reminder choices from Settings (unset = off).
WaterPrefs waterPrefsFromStorage() {
  const d = WaterPrefs.defaults;
  int minutes(String key, int fallback) {
    final v = HiveStorage.get(key);
    return v is int && v >= 0 && v < 24 * 60 ? v : fallback;
  }

  final interval = HiveStorage.get(HiveKeys.waterIntervalMinutes);
  return WaterPrefs(
    on: HiveStorage.get(HiveKeys.waterOn) == true,
    startMinutes: minutes(HiveKeys.waterStartMinutes, d.startMinutes),
    endMinutes: minutes(HiveKeys.waterEndMinutes, d.endMinutes),
    intervalMinutes: interval is int && interval >= 30 && interval <= 12 * 60
        ? interval
        : d.intervalMinutes,
  );
}

final reminderSchedulerProvider =
    Provider<ReminderScheduler>((ref) => LocalReminderScheduler());

final reminderCoordinatorProvider = Provider<ReminderCoordinator>((ref) {
  final db = ref.watch(appDatabaseProvider);
  final c = ReminderCoordinator(
    scheduler: ref.watch(reminderSchedulerProvider),
    repository: ref.watch(reminderRepositoryProvider),
    db: db,
    hideNames: () => HiveStorage.get(HiveKeys.reminderHideNames) == true,
    nudgePrefs: nudgePrefsFromStorage,
    waterPrefs: waterPrefsFromStorage,
    onDataChanged: () {
      // Something wrote medication rows / points outside the UI (a notification
      // action): tell live queries and refresh what is derived from them.
      db.notifyUpdates({
        TableUpdate.onTable(db.medicationMetrics),
        TableUpdate.onTable(db.pointRecords),
      });
      ref.invalidate(metricsStatusProvider);
      ref.invalidate(pointProvider);
    },
  );
  ref.onDispose(c.dispose);
  return c;
});

NudgePrefs _defaultNudgePrefs() => NudgePrefs.defaults;
WaterPrefs _defaultWaterPrefs() => WaterPrefs.defaults;

/// Keeps the phone's scheduled notifications equal to the reminders in the
/// database, however those rows changed (edited here, restored by a sync, …),
/// and handles "Mark as taken".
class ReminderCoordinator {
  ReminderCoordinator({
    required this.scheduler,
    required this.repository,
    required this.db,
    required this.hideNames,
    required this.onDataChanged,
    this.nudgePrefs = _defaultNudgePrefs,
    this.waterPrefs = _defaultWaterPrefs,
    this.debounce = const Duration(milliseconds: 400),
    this.listenForBackgroundEvents = true,
  });

  final ReminderScheduler scheduler;
  final ReminderRepository repository;
  final AppDatabase db;
  final bool Function() hideNames;
  final NudgePrefs Function() nudgePrefs;
  final WaterPrefs Function() waterPrefs;
  final void Function() onDataChanged;
  final Duration debounce;
  final bool listenForBackgroundEvents;

  StreamSubscription<Object?>? _sub;
  StreamSubscription<Object?>? _logSub;
  ReceivePort? _port;
  Timer? _timer;
  Future<void> _queue = Future.value();
  Future<void>? _starting;

  /// Idempotent. Safe to call on every launch; if it fails (e.g. the plugin
  /// couldn't initialise) the next call tries again instead of staying dead.
  Future<void> start() => _starting ??= _start().catchError((Object e) {
        _starting = null;
        throw e;
      });

  Future<void> _start() async {
    await scheduler.init();
    scheduler.onTaken = _handleTaken;
    if (listenForBackgroundEvents) {
      IsolateNameServer.removePortNameMapping(kReminderPortName);
      _port = ReceivePort()..listen((_) => onDataChanged());
      IsolateNameServer.registerPortWithName(_port!.sendPort, kReminderPortName);
    }
    // Emits once immediately (the initial schedule) and again on every change.
    _sub = repository.watchAll().listen((_) => _scheduleSoon());
    // Logging anything changes whether tonight's check-in is still needed, and
    // what a streak says, so rebuild when any tracker's rows change.
    _logSub = db
        .tableUpdates(TableUpdateQuery.onAllTables([
          db.symptomMetrics,
          db.foodMetrics,
          db.sleepMetrics,
          db.medicationMetrics,
          db.exerciseMetrics,
          db.urineMetrics,
          db.bowelMetrics,
          db.bpMetrics,
          db.cycleDays,
          db.smileyEntries,
        ]))
        .listen((_) => _scheduleSoon());
  }

  void _scheduleSoon() {
    _timer?.cancel();
    _timer = Timer(debounce, refresh);
  }

  /// Rebuilds the scheduled notifications now. Serialised so two overlapping
  /// calls can't interleave their cancel/schedule steps.
  Future<void> refresh() {
    _queue = _queue.then((_) => _doRefresh()).catchError((Object _) {});
    return _queue;
  }

  Future<void> _doRefresh() async {
    await scheduler.init(); // idempotent; refresh() may run before start() finishes
    final reminders = await repository.getAll();
    // Scheduling without permission queues notifications the OS then discards;
    // wait until it is granted (enableNotifications / the next refresh).
    if (!await scheduler.notificationsAllowed()) return;
    Object? reminderError;
    try {
      await scheduler.reschedule(reminders, hideNames: hideNames());
    } catch (e) {
      reminderError = e;
    }
    try {
      await _refreshNudges();
    } catch (_) {
      // Check-ins are a nicety; the next refresh tries again.
    }
    try {
      await scheduler.rescheduleWater(prefs: waterPrefs());
    } catch (_) {
      // Likewise for water reminders.
    }
    if (reminderError != null) throw reminderError;
  }

  /// Rebuilds the daily check-ins from what is logged right now. Kept apart from
  /// the reminders so a failure in one never stops the other.
  Future<void> _refreshNudges() async {
    final today = DateTime.now();
    final activity = TrackingActivity(db);
    await scheduler.rescheduleNudges(
      prefs: nudgePrefs(),
      trackedToday: await activity.trackedOn(today),
      streak: await activity.streak(today),
    );
  }

  /// Asks for notification permission if needed, then schedules. True if allowed.
  Future<bool> enableNotifications() async {
    await scheduler.init();
    var ok = await scheduler.notificationsAllowed();
    if (!ok) ok = await scheduler.requestPermission();
    if (ok) await refresh();
    return ok;
  }

  /// Shows a test note now, asking for permission first if needed. True if it was
  /// sent; false if the person has not allowed notifications.
  Future<bool> sendTestNote() async {
    final ok = await enableNotifications();
    if (ok) await scheduler.showTestNote();
    return ok;
  }

  Future<bool> get notificationsAllowed async {
    await scheduler.init();
    return scheduler.notificationsAllowed();
  }

  /// Whether reminders fire at the exact minute (see [ReminderScheduler.exactAllowed]).
  Future<bool> get exactAllowed async {
    await scheduler.init();
    return scheduler.exactAllowed();
  }

  /// Opens the phone's "Alarms & reminders" screen. Reminders switch to exact
  /// timing on the next [refresh] (the app runs one on resume).
  Future<void> requestExact() async {
    await scheduler.init();
    await scheduler.requestExact();
  }

  /// Re-runs live database queries. "Mark as taken" pressed while the app was in
  /// the background writes through another engine's connection, which this
  /// connection's streams can't see; call on resume so Home catches up.
  void refreshLiveQueries() {
    db.notifyUpdates({
      TableUpdate.onTable(db.medicationMetrics),
      TableUpdate.onTable(db.pointRecords),
    });
  }

  Future<void> _handleTaken(String reminderId) async {
    if (await ReminderActions.markTaken(db, reminderId)) onDataChanged();
  }

  void dispose() {
    _timer?.cancel();
    _sub?.cancel();
    _logSub?.cancel();
    if (_port != null) {
      IsolateNameServer.removePortNameMapping(kReminderPortName);
      _port!.close();
    }
  }
}
