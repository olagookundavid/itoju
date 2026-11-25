import 'dart:async';

import 'package:drift/drift.dart' show TableUpdate, TableUpdateQuery;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/helpers/logger.dart';
import '../data/providers.dart';
import 'sync_controller.dart';
import 'sync_tables.dart';

/// Backs the person's entries up a few minutes after they last changed
/// something, rather than only at the next scheduled time. Each change restarts
/// the wait, so a burst of logging becomes one backup.
class BackupSoon {
  BackupSoon(this._ref,
      {this.delay = const Duration(minutes: 3), Future<void> Function()? run})
      : _run = run ?? (() => _ref.read(syncControllerProvider).backupIfPending());

  final Ref _ref;
  final Duration delay;
  final Future<void> Function() _run;
  StreamSubscription<Set<TableUpdate>>? _sub;
  Timer? _timer;

  void start() {
    if (_sub != null) return;
    final db = _ref.read(appDatabaseProvider);
    final synced = db.allTables.where(
        (t) => kSyncTables.any((s) => s.client == t.actualTableName));
    _sub = db
        .tableUpdates(TableUpdateQuery.onAllTables(synced))
        .listen((_) => changed());
  }

  /// Something that gets backed up has changed: (re)start the wait.
  void changed() {
    _timer?.cancel();
    _timer = Timer(delay, () async {
      try {
        await _run();
      } catch (e) {
        debugLog('backup after changes failed: $e');
      }
    });
  }

  void stop() {
    _timer?.cancel();
    _sub?.cancel();
    _sub = null;
  }
}

final backupSoonProvider = Provider<BackupSoon>((ref) {
  final soon = BackupSoon(ref);
  ref.onDispose(soon.stop);
  return soon;
});
