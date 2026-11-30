import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../db/app_database.dart';
import '../ids.dart';
import '../models/smiley_model.dart';
import '../providers.dart';

final smileyRepositoryProvider = Provider<SmileyRepository>(
  (ref) => SmileyRepository(ref.watch(appDatabaseProvider)),
);

/// Local source of truth for mood smileys. Every write marks the row
/// sync_state=pending and bumps local_updated_at so the SyncEngine can find it;
/// deletes are soft (tombstones). No network here — the app works fully offline.
/// Unlike the tracked metrics, smileys award no points.
class SmileyRepository {
  SmileyRepository(this._db);
  final AppDatabase _db;

  static const _dayFormat = 'yyyy-MM-dd';

  /// The span of the local day [date] ('yyyy-MM-dd') as [start, end).
  static (DateTime, DateTime) _dayBounds(String date) {
    final d = DateFormat(_dayFormat).parseStrict(date);
    final start = DateTime(d.year, d.month, d.day);
    return (start, DateTime(d.year, d.month, d.day + 1));
  }

  /// Sets the mood for [date] ('yyyy-MM-dd'). One mood per day: choosing again
  /// changes that day's mood instead of adding another, and a past day is stored
  /// on that day (at noon), not today.
  Future<void> addSmiley(int smileyId, List<String> tags, String date) async {
    final now = DateTime.now();
    final (start, end) = _dayBounds(date);
    final isToday = !now.isBefore(start) && now.isBefore(end);
    final grantedAt = isToday ? now : start.add(const Duration(hours: 12));

    final sameDay = await (_db.select(_db.smileyEntries)
          ..where((t) =>
              t.deletedAt.isNull() &
              t.grantedAt.isBiggerOrEqualValue(start) &
              t.grantedAt.isSmallerThanValue(end))
          ..orderBy([
            (t) => OrderingTerm(expression: t.grantedAt, mode: OrderingMode.desc),
          ]))
        .get();

    if (sameDay.isEmpty) {
      await _db.into(_db.smileyEntries).insert(SmileyEntriesCompanion.insert(
            id: IdMinter.v7(),
            localUpdatedAt: now,
            smileyId: smileyId,
            grantedAt: grantedAt,
            tags: Value(List<String>.from(tags)),
            updatedAt: Value(now),
          ));
      return;
    }

    await _db.transaction(() async {
      await (_db.update(_db.smileyEntries)
            ..where((t) => t.id.equals(sameDay.first.id)))
          .write(SmileyEntriesCompanion(
        smileyId: Value(smileyId),
        tags: Value(List<String>.from(tags)),
        grantedAt: Value(grantedAt),
        updatedAt: Value(now),
        localUpdatedAt: Value(now),
        syncState: const Value('pending'),
      ));
      // Extra entries for the same day (older app versions added one per tap)
      // are retired so the day has a single mood.
      for (final extra in sameDay.skip(1)) {
        await (_db.update(_db.smileyEntries)..where((t) => t.id.equals(extra.id)))
            .write(SmileyEntriesCompanion(
          deletedAt: Value(now),
          updatedAt: Value(now),
          localUpdatedAt: Value(now),
          syncState: const Value('pending'),
        ));
      }
    });
  }

  /// The latest live smiley entry granted on [date] (a 'yyyy-MM-dd' string), or
  /// null if none.
  Future<LatestSmiley?> getLatestForDate(String date) async {
    final (start, end) = _dayBounds(date);
    final r = await (_db.select(_db.smileyEntries)
          ..where((t) =>
              t.deletedAt.isNull() &
              t.grantedAt.isBiggerOrEqualValue(start) &
              t.grantedAt.isSmallerThanValue(end))
          ..orderBy([
            (t) => OrderingTerm(expression: t.grantedAt, mode: OrderingMode.desc),
          ])
          ..limit(1))
        .getSingleOrNull();
    if (r == null) return null;
    return LatestSmiley(id: r.smileyId, tags: List<String>.from(r.tags));
  }

  /// How many of the last [days] days had each mood, grouped by smiley. All catalog smileys are included (missing ones backfilled to 0)
  /// so consumers can index by id safely; also returns the grand total.
  Future<SmileyCounts> countsForLastDays(int days) async {
    final cutoff = DateTime.now().subtract(Duration(days: days));

    // One mood per day: if a day has several entries (older versions added one
    // per tap, or two devices synced), only its latest counts.
    final rows = await (_db.select(_db.smileyEntries)
          ..where((t) =>
              t.deletedAt.isNull() & t.grantedAt.isBiggerOrEqualValue(cutoff))
          ..orderBy([
            (t) => OrderingTerm(expression: t.grantedAt, mode: OrderingMode.desc),
          ]))
        .get();
    final fmt = DateFormat(_dayFormat);
    final seenDays = <String>{};
    final counts = <int, int>{};
    var total = 0;
    for (final r in rows) {
      if (!seenDays.add(fmt.format(r.grantedAt))) continue;
      counts[r.smileyId] = (counts[r.smileyId] ?? 0) + 1;
      total++;
    }

    final catalog = await (_db.select(_db.smileyCatalog)
          ..orderBy([(t) => OrderingTerm(expression: t.id)]))
        .get();
    final smileys = catalog
        .map((cat) => SmileyModel(
              id: cat.id,
              name: cat.name,
              count: counts[cat.id] ?? 0,
            ))
        .toList();

    return SmileyCounts(smileys, total);
  }
}
