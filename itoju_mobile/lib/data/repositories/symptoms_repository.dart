import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../account_service.dart';
import '../db/app_database.dart';
import '../limits.dart';
import '../ids.dart';
import '../models/symptoms_model.dart';
import '../providers.dart';

final symptomsRepositoryProvider = Provider<SymptomsRepository>(
  (ref) => SymptomsRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(accountServiceProvider),
  ),
);

/// Symptoms are one-per-(symptom, day): the row id is a deterministic UUIDv5 of
/// (account, symptom, date). Re-adding a removed symptom revives its tombstone
/// (keeping any severities) rather than duplicating — mirroring the backend.
class SymptomsRepository {
  SymptomsRepository(this._db, this._account);
  final AppDatabase _db;
  final AccountService _account;

  /// The seeded symptom catalog (replaces the old `allsymptoms` API call).
  Future<List<SymptomsModel>> getCatalog() async {
    final rows = await (_db.select(_db.symptoms)
          ..orderBy([(t) => OrderingTerm(expression: t.name)]))
        .get();
    return rows.map((r) => SymptomsModel(r.id, r.name)).toList();
  }

  /// The symptom the user has logged on the most distinct days (live entries
  /// only), or null if they haven't logged any. Ties go to the lower catalog id so
  /// the answer is stable.
  Future<SymptomsModel?> mostLogged() async {
    final rows = await _db.customSelect(
      'SELECT s.id AS id, s.name AS name, COUNT(*) AS n '
      'FROM symptom_metrics m JOIN symptoms s ON s.id = m.symptoms_id '
      'WHERE m.deleted_at IS NULL '
      'GROUP BY s.id, s.name ORDER BY n DESC, s.id ASC LIMIT 1',
    ).get();
    if (rows.isEmpty) return null;
    return SymptomsModel(rows.first.read<int>('id'), rows.first.read<String>('name'));
  }

  Future<List<SymptomsMetricModel>> getForDate(String date) async {
    final query = _db.select(_db.symptomMetrics).join([
      innerJoin(_db.symptoms,
          _db.symptoms.id.equalsExp(_db.symptomMetrics.symptomsId)),
    ])
      ..where(_db.symptomMetrics.date.equals(date) &
          _db.symptomMetrics.deletedAt.isNull());
    final rows = await query.get();
    return rows.map((r) {
      final m = r.readTable(_db.symptomMetrics);
      final s = r.readTable(_db.symptoms);
      return SymptomsMetricModel(
        m.id,
        s.name,
        m.morningSeverity,
        m.afternoonSeverity,
        m.nightSeverity,
      );
    }).toList();
  }

  /// Returns true if the symptom was added (new or revived); false if a live row
  /// already exists for that (symptom, day).
  Future<bool> create(int symptomId, String date) async {
    final account = await _account.deterministicNamespaceId();
    final id = IdMinter.symptoms(account, symptomId, date);
    final now = DateTime.now();

    final existing = await (_db.select(_db.symptomMetrics)
          ..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    if (existing != null && existing.deletedAt == null) {
      return false; // live duplicate
    }
    if (existing != null) {
      // Revive a tombstone, keeping its severities. No new points: deleting an
      // entry does not take its points back, so adding it again would otherwise
      // pay +10 every time round.
      await (_db.update(_db.symptomMetrics)..where((t) => t.id.equals(id)))
          .write(SymptomMetricsCompanion(
        deletedAt: const Value(null),
        updatedAt: Value(now),
        localUpdatedAt: Value(now),
        syncState: const Value('pending'),
      ));
      return true;
    } else {
      await _db.into(_db.symptomMetrics).insert(SymptomMetricsCompanion.insert(
            id: id,
            localUpdatedAt: now,
            symptomsId: symptomId,
            date: date,
            updatedAt: Value(now),
          ));
    }
    await _awardPoints(date, 10, 'Symptoms');
    return true;
  }

  Future<void> update(String id, double morning, double afternoon,
      double night, String date) async {
    final now = DateTime.now();
    await (_db.update(_db.symptomMetrics)
          ..where((t) => t.id.equals(id) & t.deletedAt.isNull()))
        .write(SymptomMetricsCompanion(
      morningSeverity: Value(clampUnit(morning)),
      afternoonSeverity: Value(clampUnit(afternoon)),
      nightSeverity: Value(clampUnit(night)),
      updatedAt: Value(now),
      localUpdatedAt: Value(now),
      syncState: const Value('pending'),
    ));
  }

  Future<void> delete(String id) async {
    final now = DateTime.now();
    await (_db.update(_db.symptomMetrics)..where((t) => t.id.equals(id))).write(
      SymptomMetricsCompanion(
        deletedAt: Value(now),
        updatedAt: Value(now),
        localUpdatedAt: Value(now),
        syncState: const Value('pending'),
      ),
    );
  }

  Future<void> _awardPoints(String date, int points, String scope) async {
    await _db.into(_db.pointRecords).insert(PointRecordsCompanion.insert(
          id: IdMinter.v7(),
          localUpdatedAt: DateTime.now(),
          point: points,
          scope: scope,
          date: date,
        ));
  }
}
