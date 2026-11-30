import 'dart:convert';

import 'package:dio/dio.dart' show DioException;
import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/Storage/secure_store.dart';
import '../core/helpers/logger.dart';
import '../data/account_service.dart';
import '../data/db/app_database.dart';
import '../data/ids.dart';
import '../data/providers.dart';
import '../data/repositories/points_repository.dart';
import '../services/dio_provider.dart';
import 'sync_tables.dart';

/// Gates cloud sync. Sync is paywalled server-side; this is the client-side
/// pre-check so we don't attempt a (would-be 402) sync when the user isn't
/// entitled. The flag is refreshed from the server's /v1/user/entitlements
/// endpoint (which reflects the RevenueCat-driven subscription) and cached in
/// SyncMeta so gating works offline too.
abstract class EntitlementService {
  Future<bool> isSyncEnabled();
  Future<void> refreshFromServer();
}

class ServerEntitlementService implements EntitlementService {
  ServerEntitlementService(this._ref);
  final Ref _ref;

  AppDatabase get _db => _ref.read(appDatabaseProvider);

  @override
  Future<bool> isSyncEnabled() async {
    // MVP (pre-launch): cloud sync is FREE for any signed-in user — no paid
    // entitlement, no paywall. Gating on the cached "syncEnabled" flag is
    // disabled (not deleted); restore it when monetization ships. See
    // ARCHITECTURE_AND_DECISIONS.md (D11).
    final hasToken =
        (await SecureStore.read(SecureKeys.token) ?? '').isNotEmpty;
    return hasToken;

    // Paywalled version — restore post-MVP:
    // if (!hasToken) return false;
    // final row = await (_db.select(_db.syncMeta)
    //       ..where((t) => t.key.equals('syncEnabled')))
    //     .getSingleOrNull();
    // return row?.value == 'true';
  }

  @override
  Future<void> refreshFromServer() async {
    try {
      final res = await _ref.read(dioProvider).get('user/entitlements');
      final enabled =
          ((res.data?['entitlements'] as Map?)?['sync'] ?? false) == true;
      await _db.into(_db.syncMeta).insertOnConflictUpdate(
            SyncMetaCompanion.insert(
                key: 'syncEnabled', value: Value(enabled ? 'true' : 'false')),
          );
    } catch (_) {
      // Offline or unauthorized — keep the cached value.
    }
  }
}

final entitlementServiceProvider = Provider<EntitlementService>(
  (ref) => ServerEntitlementService(ref),
);

/// Transport for the two sync endpoints. An interface so tests can substitute a
/// fake without a live server. `until`/`cursors` continue a paginated pull
/// sweep: the server answers page 1 with a stable watermark and per-table
/// keyset cursors, and every follow-up page passes both back unchanged.
abstract class SyncApi {
  Future<Map<String, dynamic>> push(List<Map<String, dynamic>> changes);
  Future<Map<String, dynamic>> pull(String since, int limit,
      {String? until, Map<String, dynamic> cursors, List<String>? tables});
}

/// The real transport over the authed Dio.
class DioSyncApi implements SyncApi {
  DioSyncApi(this._ref);
  final Ref _ref;

  @override
  Future<Map<String, dynamic>> push(List<Map<String, dynamic>> changes) async {
    final dio = _ref.read(dioProvider);
    final res = await dio.post('sync/push', data: {'changes': changes});
    return Map<String, dynamic>.from(res.data as Map);
  }

  @override
  Future<Map<String, dynamic>> pull(String since, int limit,
      {String? until,
      Map<String, dynamic> cursors = const {},
      List<String>? tables}) async {
    final dio = _ref.read(dioProvider);
    final res = await dio.post('sync/pull', data: {
      'since': since,
      'limit': limit,
      if (until != null) 'until': until,
      if (cursors.isNotEmpty) 'cursors': cursors,
      if (tables != null) 'tables': tables,
    });
    return Map<String, dynamic>.from(res.data as Map);
  }
}

final syncApiProvider = Provider<SyncApi>((ref) => DioSyncApi(ref));

final syncEngineProvider = Provider<SyncEngine>((ref) => SyncEngine(ref));

/// Why a sync attempt ended — lets the UI tell the user the actual reason
/// instead of a catch-all "couldn't back up".
enum SyncOutcome {
  /// Push + pull completed.
  synced,

  /// No session token — the user isn't signed in.
  notSignedIn,

  /// A different account is signed in than this device is bound to; sync is
  /// refused until the switch is resolved (keep-or-erase at sign-in).
  accountSwitchPending,

  /// Couldn't reach the server (offline or a timeout).
  offlineOrServerError,

  /// The server refused the session token: it has expired or been revoked, so
  /// the person has to sign in again before anything is backed up.
  sessionExpired,

  /// The server answered with an error (a 5xx): its problem, not the phone's.
  serverError,

  /// A sync was already in progress; this trigger was a no-op.
  busy,
}

/// Result of the pre-sync account binding check.
enum _BindResult { ok, switchPending, unavailable }

/// The client half of the offline-first sync protocol. Pushes locally-pending
/// rows, then pulls the server delta, applying last-write-wins by updated_at.
/// The SyncEngine is the ONLY thing that touches the network for health data;
/// repositories never do.
class SyncEngine {
  SyncEngine(this._ref);
  final Ref _ref;

  bool _running = false;

  AppDatabase get _db => _ref.read(appDatabaseProvider);
  SyncApi get _api => _ref.read(syncApiProvider);

  /// Push then pull, once, guarded so overlapping triggers don't stack. Returns
  /// a [SyncOutcome] describing what happened, so callers (and the UI) can tell
  /// "not signed in" from "offline" from "account switch pending" instead of a
  /// bare success/fail. Never throws — every failure maps to an outcome, so
  /// each trigger (manual, launch, resume, reconnect) degrades gracefully.
  Future<SyncOutcome> syncNow() async {
    if (_running) return SyncOutcome.busy;
    try {
      if (!await _ref.read(entitlementServiceProvider).isSyncEnabled()) {
        return SyncOutcome.notSignedIn;
      }
      _running = true;
      try {
        switch (await _bindIfNeeded()) {
          case _BindResult.switchPending:
            return SyncOutcome.accountSwitchPending;
          case _BindResult.unavailable:
            return SyncOutcome.offlineOrServerError;
          case _BindResult.ok:
            break;
        }
        await push();
        await pull();
        return SyncOutcome.synced;
      } finally {
        _running = false;
      }
    } on DioException catch (e) {
      debugLog('sync failed: $e');
      final code = e.response?.statusCode;
      if (code == 401) return SyncOutcome.sessionExpired;
      if (code != null && code >= 500) return SyncOutcome.serverError;
      return SyncOutcome.offlineOrServerError;
    } catch (e) {
      debugLog('sync failed: $e');
      return SyncOutcome.offlineOrServerError;
    }
  }

  /// Whether any row is waiting to be backed up.
  Future<bool> hasPending() async {
    for (final spec in kSyncTables) {
      final rows = await _db.customSelect(
        'SELECT 1 FROM ${spec.client} WHERE sync_state = ?1 LIMIT 1',
        variables: [Variable<String>('pending')],
      ).get();
      if (rows.isNotEmpty) return true;
    }
    return false;
  }

  // --- push ---

  /// The server caps a push at 500 rows per table per request, so pending rows
  /// are drained in chunks: each round sends up to one chunk per table, marks
  /// the acked rows synced, and repeats until nothing is pending. A user with
  /// months of offline data therefore syncs in several requests instead of
  /// wedging on one oversized batch.
  static const _pushChunk = 500;

  Future<void> push() async {
    var guard = 0;
    while (guard++ < 200) {
      final changes = <Map<String, dynamic>>[];
      for (final spec in kSyncTables) {
        final rows = await _db.customSelect(
          'SELECT * FROM ${spec.client} WHERE sync_state = ?1 LIMIT $_pushChunk',
          variables: [Variable<String>('pending')],
        ).get();
        if (rows.isEmpty) continue;

        final payload = rows.map((r) {
          final d = r.data;
          final m = <String, dynamic>{'id': d['id']};
          for (final c in spec.cols) {
            m[c.name] = _toJson(c.kind, d[c.local]);
          }
          m['updated_at'] = _tsToIso(
              (d['updated_at'] as int?) ?? (d['local_updated_at'] as int));
          m['deleted_at'] =
              d['deleted_at'] == null ? null : _tsToIso(d['deleted_at'] as int);
          return m;
        }).toList();
        changes.add({'table': spec.backend, 'rows': payload});
      }
      if (changes.isEmpty) return;

      final resp = await _api.push(changes);
      final results = (resp['results'] as Map?) ?? {};
      // Rows that changed state this round (acked or quarantined). Rows the server
      // asked us to `retry` stay pending and don't count, so a round of only
      // retries ends the loop instead of spinning.
      var progressed = 0;
      await _db.transaction(() async {
        for (final spec in kSyncTables) {
          final list = (results[spec.backend] as List?) ?? [];
          for (final r in list) {
            final status = r['status'];
            if (status == 'applied' || status == 'stale') {
              await _db.customStatement(
                'UPDATE ${spec.client} SET sync_state = ? WHERE id = ?',
                ['synced', r['id']],
              );
              progressed++;
            } else if (status == 'rejected') {
              // Quarantine: a rejected row (foreign id) will never be accepted —
              // stop re-sending it every sync. It stays local-only.
              await _db.customStatement(
                'UPDATE ${spec.client} SET sync_state = ? WHERE id = ?',
                ['rejected', r['id']],
              );
              progressed++;
            }
            // 'retry' (e.g. a cycle day whose cycle hasn't landed yet) and any
            // unknown status: leave the row pending for the next sync.
          }
        }
      });
      // Nothing moved this round: don't spin on rows the server won't take yet.
      if (progressed == 0) return;
    }
  }

  // --- pull ---

  /// Pulls the server delta in a paginated sweep. Every page of one sweep runs
  /// against the SAME server-chosen upper bound (`until`) and resumes each
  /// table from the keyset cursor the server returned, so a table with more
  /// rows than one page can never have rows skipped. The persisted watermark
  /// only advances once the sweep completes — an interrupted sweep simply
  /// re-runs from the old watermark (applies are idempotent).
  Future<void> pull() async {
    final since = await _meta('pullWatermark') ?? '';
    String? until;
    var cursors = <String, dynamic>{};
    // null = every table (first page). After that, only the tables that still
    // have a cursor: a table that already finished must not be re-sent and
    // re-applied on every follow-up page.
    List<String>? tables;
    var hasMore = true;
    var guard = 0;
    while (hasMore && guard++ < 1000) {
      final resp = await _api.pull(since, 500,
          until: until, cursors: cursors, tables: tables);
      final changes = (resp['changes'] as Map?) ?? {};
      await _db.transaction(() async {
        for (final spec in kSyncTables) {
          final rows = (changes[spec.backend] as List?) ?? [];
          for (final row in rows) {
            await _applyRemote(spec, Map<String, dynamic>.from(row as Map));
          }
        }
      });
      until = (resp['watermark'] as String?) ?? until;
      cursors = Map<String, dynamic>.from(resp['cursors'] as Map? ?? {});
      tables = cursors.keys.toList();
      hasMore = (resp['has_more'] as bool?) ?? false;
    }
    if (until != null && !hasMore) {
      await _setMeta('pullWatermark', until);
      // A signed-in account's point catch-up (registration points, days with
      // entries but no award) waits for this first download, and the screen asks
      // for points before it has run. Do it now that it is done — the points
      // display updates itself when the rows land. Never let it fail the sync.
      try {
        await _ref.read(pointsRepositoryProvider).ensureBackfill();
      } catch (e) {
        debugLog('points catch-up failed: $e');
      }
    }
  }

  Future<void> _applyRemote(
      SyncTableSpec spec, Map<String, dynamic> row) async {
    final id = row['id'] as String;
    final remoteUpdated = DateTime.parse(row['updated_at'] as String).toUtc();

    final local = await _db.customSelect(
      'SELECT updated_at, local_updated_at, sync_state FROM ${spec.client} WHERE id = ?1',
      variables: [Variable<String>(id)],
    ).getSingleOrNull();
    if (local != null && local.data['sync_state'] == 'pending') {
      // updated_at can be NULL on rows never stamped by a repository; the local
      // edit time is the next-best LWW comparator.
      final localSeconds = (local.data['updated_at'] as int?) ??
          (local.data['local_updated_at'] as int);
      final localUpdated =
          DateTime.fromMillisecondsSinceEpoch(localSeconds * 1000, isUtc: true);
      // Keep the local unsynced edit unless the server's is strictly newer.
      if (!remoteUpdated.isAfter(localUpdated)) return;
    }

    final cols = <String>['id'];
    final vals = <dynamic>[id];
    for (final c in spec.cols) {
      cols.add(c.local);
      vals.add(_toDb(c.kind, row[c.name]));
    }
    // When two backend tables share one local row (settings), applying one
    // table's newer remote values must not mark the OTHER table's unsent local
    // edit as synced — keep the row pending so it is pushed next round.
    final sharesLocalRow =
        kSyncTables.where((t) => t.client == spec.client).length > 1;
    final keepPending = sharesLocalRow &&
        local != null &&
        local.data['sync_state'] == 'pending';
    cols.addAll(['updated_at', 'deleted_at', 'sync_state', 'local_updated_at']);
    vals.add(_isoToTs(row['updated_at'] as String));
    vals.add(row['deleted_at'] == null
        ? null
        : _isoToTs(row['deleted_at'] as String));
    vals.add(keepPending ? 'pending' : 'synced');
    vals.add(DateTime.now().millisecondsSinceEpoch ~/ 1000);

    final placeholders = List.filled(cols.length, '?').join(', ');
    final updates =
        cols.where((c) => c != 'id').map((c) => '$c = excluded.$c').join(', ');
    await _db.customStatement(
      'INSERT INTO ${spec.client} (${cols.join(', ')}) VALUES ($placeholders) '
      'ON CONFLICT(id) DO UPDATE SET $updates',
      vals,
    );
  }

  // --- account binding (anonymous local account -> server user) ---

  /// On the first authenticated sync, re-key deterministic rows minted under the
  /// anonymous local account to the server user id, so the same day maps to the
  /// same id the server computes. Safe because nothing has synced yet. Runs once.
  ///
  /// Returns false — refusing the sync — when the CURRENT session belongs to a
  /// different server user than the one this device's data is bound to: pushing
  /// would upload user A's health data into user B's account and pulling would
  /// merge B's cloud data into A's local store. The switch must be resolved
  /// explicitly (keep-or-erase at sign-in) before sync resumes.
  Future<_BindResult> _bindIfNeeded() async {
    // boundServerUserId is written by the sign-in flow before the first sync. A
    // session from a build predating that flow won't have it — self-heal by
    // asking the server who the token belongs to.
    final account = _ref.read(accountServiceProvider);
    var serverUserId = await account.boundServerUserId();
    if (serverUserId == null || serverUserId.isEmpty) {
      final fetched = await _fetchAuthedUserId();
      // Couldn't confirm the token's owner — offline or the token was rejected.
      if (fetched == null || fetched.isEmpty) return _BindResult.unavailable;
      serverUserId = fetched;
      await account.setBoundServerUserId(serverUserId);
      await SecureStore.write(SecureKeys.currentServerUserId, serverUserId);
    }
    final current = await SecureStore.read(SecureKeys.currentServerUserId);
    if (current != null && current.isNotEmpty && current != serverUserId) {
      debugLog('sync refused: signed-in user differs from bound user');
      return _BindResult.switchPending;
    }
    // Re-key exactly once, tracked separately from boundServerUserId (which is
    // set at login, before this runs).
    if (await _meta('reKeyed') == 'true') return _BindResult.ok;
    final localAccount = await account.localAccountId();
    if (localAccount != serverUserId) {
      await _rekeyDeterministicIds(localAccount, serverUserId);
    }
    await _setMeta('reKeyed', 'true');
    return _BindResult.ok;
  }

  Future<void> _rekeyDeterministicIds(String from, String to) async {
    await _db.transaction(() async {
      // food (id = v5(account, date))
      final foods =
          await _db.customSelect('SELECT id, date FROM food_metrics').get();
      for (final r in foods) {
        final date = r.data['date'] as String;
        await _reid(
            'food_metrics', r.data['id'] as String, IdMinter.food(to, date));
      }
      // symptoms (id = v5(account, symptomsId, date))
      final syms = await _db
          .customSelect('SELECT id, symptoms_id, date FROM symptom_metrics')
          .get();
      for (final r in syms) {
        await _reid(
            'symptom_metrics',
            r.data['id'] as String,
            IdMinter.symptoms(
                to, r.data['symptoms_id'] as int, r.data['date'] as String));
      }
      // cycles (id = v5(account, startDate)) + fix cycle_days.cycle_id refs
      final cycles = await _db
          .customSelect('SELECT id, start_date FROM menstrual_cycles')
          .get();
      for (final r in cycles) {
        final oldId = r.data['id'] as String;
        final newId = IdMinter.cycle(to, r.data['start_date'] as String);
        await _db.customStatement(
            'UPDATE cycle_days SET cycle_id = ? WHERE cycle_id = ?',
            [newId, oldId]);
        await _reid('menstrual_cycles', oldId, newId);
      }
      // cycle days (id = v5(account, cycleId, date)) — after their parents, so
      // cycle_id already carries the new deterministic value.
      final days = await _db
          .customSelect('SELECT id, cycle_id, date FROM cycle_days')
          .get();
      for (final r in days) {
        await _reid(
            'cycle_days',
            r.data['id'] as String,
            IdMinter.cycleDay(
                to, r.data['cycle_id'] as String, r.data['date'] as String));
      }
      // tracked-metric / condition selections (id = v5(account, key))
      final tms = await _db
          .customSelect('SELECT id, metric_id FROM user_tracked_metrics')
          .get();
      for (final r in tms) {
        await _reid('user_tracked_metrics', r.data['id'] as String,
            IdMinter.trackedMetric(to, r.data['metric_id'] as int));
      }
      final cds = await _db
          .customSelect('SELECT id, condition_id FROM user_conditions')
          .get();
      for (final r in cds) {
        await _reid('user_conditions', r.data['id'] as String,
            IdMinter.condition(to, r.data['condition_id'] as int));
      }
      // point records: only the deterministic ones carry the account in their id
      // (registration, once-per-day catch-up/Food); per-entry awards are random.
      final pts = await _db
          .customSelect('SELECT id, scope, date FROM point_records')
          .get();
      for (final r in pts) {
        final id = r.data['id'] as String;
        final scope = r.data['scope'] as String;
        final date = r.data['date'] as String;
        if (id == IdMinter.pointRegister(from)) {
          await _reid('point_records', id, IdMinter.pointRegister(to));
        } else if (id == IdMinter.pointDay(from, scope, date)) {
          await _reid('point_records', id, IdMinter.pointDay(to, scope, date));
        }
      }
      // settings (single row)
      await _reid(
          'user_settings', IdMinter.settings(from), IdMinter.settings(to));
    });
    // From now on deterministic ids derive from the server user id.
  }

  /// Renames a row's id, merging when the target id already exists (a row for
  /// the same day was created under the new namespace during the binding
  /// window). The newer edit wins; the loser is dropped — without this, the
  /// UPDATE would hit a PK collision and abort the whole re-key transaction,
  /// permanently wedging binding.
  Future<void> _reid(String table, String oldId, String newId) async {
    if (oldId == newId) return;
    final clash = await _db.customSelect(
      'SELECT updated_at FROM $table WHERE id = ?1',
      variables: [Variable<String>(newId)],
    ).getSingleOrNull();
    if (clash != null) {
      final old = await _db.customSelect(
        'SELECT updated_at FROM $table WHERE id = ?1',
        variables: [Variable<String>(oldId)],
      ).getSingleOrNull();
      if (old == null) return;
      final oldTs = (old.data['updated_at'] as int?) ?? 0;
      final newTs = (clash.data['updated_at'] as int?) ?? 0;
      if (oldTs > newTs) {
        await _db.customStatement('DELETE FROM $table WHERE id = ?', [newId]);
      } else {
        await _db.customStatement('DELETE FROM $table WHERE id = ?', [oldId]);
        return;
      }
    }
    await _db.customStatement(
        'UPDATE $table SET id = ? WHERE id = ?', [newId, oldId]);
  }

  /// Asks the server who the current session token belongs to (used to self-heal
  /// a missing binding from a pre-binding build). Null when offline/unauthorized.
  Future<String?> _fetchAuthedUserId() async {
    try {
      final res = await _ref.read(dioProvider).get('users/profile');
      return (res.data?['user'] as Map?)?['id'] as String?;
    } catch (_) {
      return null;
    }
  }

  // --- SyncMeta helpers ---

  Future<String?> _meta(String key) async {
    final row = await (_db.select(_db.syncMeta)
          ..where((t) => t.key.equals(key)))
        .getSingleOrNull();
    return row?.value;
  }

  Future<void> _setMeta(String key, String value) async {
    await _db.into(_db.syncMeta).insertOnConflictUpdate(
        SyncMetaCompanion.insert(key: key, value: Value(value)));
  }

  // --- value (de)serialization: SQLite storage <-> sync JSON ---

  static dynamic _toJson(ColKind kind, dynamic dbVal) {
    switch (kind) {
      case ColKind.tags:
        return dbVal == null ? <String>[] : jsonDecode(dbVal as String);
      case ColKind.boolean:
        return (dbVal as int) == 1;
      case ColKind.timestamp:
        return _tsToIso(dbVal as int);
      default:
        return dbVal;
    }
  }

  static dynamic _toDb(ColKind kind, dynamic jsonVal) {
    switch (kind) {
      case ColKind.tags:
        return jsonEncode(jsonVal ?? const <String>[]);
      case ColKind.boolean:
        return (jsonVal == true) ? 1 : 0;
      case ColKind.timestamp:
        return _isoToTs(jsonVal as String);
      default:
        return jsonVal;
    }
  }

  static String _tsToIso(int seconds) =>
      DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true)
          .toIso8601String();

  static int _isoToTs(String iso) =>
      DateTime.parse(iso).toUtc().millisecondsSinceEpoch ~/ 1000;
}
