import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:itoju_mobile/core/Storage/secure_store.dart';
import 'package:itoju_mobile/core/Storage/storage_class.dart';
import 'package:itoju_mobile/data/db/app_database.dart';
import 'package:itoju_mobile/data/models/bowel_model.dart';
import 'package:itoju_mobile/data/providers.dart';
import 'package:itoju_mobile/data/repositories/bowel_repository.dart';
import 'package:itoju_mobile/services/dio_provider.dart';
import 'package:itoju_mobile/sync/backup_soon.dart';
import 'package:itoju_mobile/sync/sync_controller.dart';
import 'package:itoju_mobile/sync/sync_engine.dart';
import 'package:itoju_mobile/sync/sync_schedule.dart';

/// A sync server that always fails the way a real one can.
class _FailingApi implements SyncApi {
  _FailingApi(this.status);
  final int? status; // null = no answer at all (offline / timeout)

  Never _fail() => throw DioException(
        requestOptions: RequestOptions(path: 'sync/push'),
        type: status == null ? DioExceptionType.connectionError : DioExceptionType.badResponse,
        response: status == null
            ? null
            : Response(requestOptions: RequestOptions(path: 'sync/push'), statusCode: status),
      );

  @override
  Future<Map<String, dynamic>> push(List<Map<String, dynamic>> changes) async => _fail();

  @override
  Future<Map<String, dynamic>> pull(String since, int limit,
          {String? until, Map<String, dynamic> cursors = const {}, List<String>? tables}) async =>
      _fail();
}

void main() {
  setUpAll(() async => Hive.openBox(HiveKeys.appBox, bytes: Uint8List(0)));
  tearDownAll(() => Hive.close());

  late AppDatabase db;
  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    FlutterSecureStorage.setMockInitialValues({
      'token': 'tok',
      'bound_server_user_id': 'server-1',
      'current_server_user_id': 'server-1',
    });
    await HiveStorage.delete(HiveKeys.sessionExpired);
    await HiveStorage.delete(HiveKeys.syncCadence);
  });
  tearDown(() => db.close());

  ProviderContainer containerWith(SyncApi api) {
    final c = ProviderContainer(overrides: [
      appDatabaseProvider.overrideWithValue(db),
      syncApiProvider.overrideWithValue(api),
    ]);
    addTearDown(c.dispose);
    return c;
  }

  Future<void> logSomething(ProviderContainer c) => c
      .read(bowelRepositoryProvider)
      .create('2026-05-01', BowelModel(time: '08:00', tags: const [], type: 3, pain: 0.1));

  group('why a backup failed', () {
    test('a refused session is "session expired"', () async {
      final c = containerWith(_FailingApi(401));
      await logSomething(c);
      expect(await c.read(syncEngineProvider).syncNow(), SyncOutcome.sessionExpired);
    });

    test('a server error is the server\'s fault', () async {
      for (final code in [500, 502, 503]) {
        final c = containerWith(_FailingApi(code));
        expect(await c.read(syncEngineProvider).syncNow(), SyncOutcome.serverError,
            reason: '$code');
      }
    });

    test('no answer at all is offline', () async {
      final c = containerWith(_FailingApi(null));
      expect(await c.read(syncEngineProvider).syncNow(), SyncOutcome.offlineOrServerError);
    });

    test('other client errors are not mistaken for either', () async {
      final c = containerWith(_FailingApi(400));
      expect(await c.read(syncEngineProvider).syncNow(), SyncOutcome.offlineOrServerError);
    });
  });

  group('hasPending', () {
    test('false on a fresh phone, true once something is logged', () async {
      final c = containerWith(_FailingApi(null));
      expect(await c.read(syncEngineProvider).hasPending(), isFalse);
      await logSomething(c);
      expect(await c.read(syncEngineProvider).hasPending(), isTrue);
    });
  });

  group('SyncSchedule.isBackupStale', () {
    final now = DateTime(2026, 12, 25, 9);
    DateTime ago(int d) => now.subtract(Duration(days: d));

    test('daily: stale after more than 3 days', () {
      expect(SyncSchedule.isBackupStale(now, ago(3), SyncSchedule.daily), isFalse);
      expect(SyncSchedule.isBackupStale(now, ago(4), SyncSchedule.daily), isTrue);
    });

    test('weekly and monthly allow for their longer gaps', () {
      expect(SyncSchedule.isBackupStale(now, ago(8), SyncSchedule.weekly), isFalse);
      expect(SyncSchedule.isBackupStale(now, ago(11), SyncSchedule.weekly), isTrue);
      expect(SyncSchedule.isBackupStale(now, ago(35), SyncSchedule.monthly), isFalse);
      expect(SyncSchedule.isBackupStale(now, ago(41), SyncSchedule.monthly), isTrue);
    });

    test('never when backups are off, or nothing has been backed up yet', () {
      expect(SyncSchedule.isBackupStale(now, ago(90), SyncSchedule.off), isFalse);
      expect(SyncSchedule.isBackupStale(now, null, SyncSchedule.daily), isFalse);
    });
  });

  group('backup shortly after changes', () {
    test('only for the default daily cadence, and only when something is pending',
        () async {
      final api = _CountingApi();
      final c = containerWith(api);
      final controller = c.read(syncControllerProvider);

      await controller.backupIfPending();
      expect(api.pushes, 0, reason: 'nothing logged, nothing to send');

      await logSomething(c);
      await controller.setCadence(SyncSchedule.weekly);
      await controller.backupIfPending();
      expect(api.pushes, 0, reason: 'they chose weekly');

      await controller.setCadence(SyncSchedule.off);
      await controller.backupIfPending();
      expect(api.pushes, 0, reason: 'they chose none');

      await controller.setCadence(SyncSchedule.daily);
      await controller.backupIfPending();
      expect(api.pushes, greaterThan(0));
    });

    test('a burst of changes becomes one backup, a little after the last', () async {
      final c = containerWith(_CountingApi());
      var runs = 0;
      final soon = BackupSoon(c.read(Provider((ref) => ref)),
          delay: const Duration(milliseconds: 60), run: () async => runs++);
      addTearDown(soon.stop);

      soon.changed();
      await Future<void>.delayed(const Duration(milliseconds: 30));
      soon.changed();
      await Future<void>.delayed(const Duration(milliseconds: 30));
      soon.changed();
      expect(runs, 0, reason: 'each change restarts the wait');

      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(runs, 1);
    });

    test('logging something starts the wait', () async {
      final c = containerWith(_CountingApi());
      var runs = 0;
      final soon = BackupSoon(c.read(Provider((ref) => ref)),
          delay: const Duration(milliseconds: 40), run: () async => runs++);
      addTearDown(soon.stop);
      soon.start();

      await logSomething(c);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(runs, greaterThanOrEqualTo(1));
    });

    test('a failing backup never throws out of the timer', () async {
      final c = containerWith(_CountingApi());
      final soon = BackupSoon(c.read(Provider((ref) => ref)),
          delay: const Duration(milliseconds: 20),
          run: () async => throw StateError('boom'));
      addTearDown(soon.stop);
      soon.changed();
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
  });

  group('the session-expired flag', () {
    Future<Dio> dioAnswering(int status) async {
      final dio = Dio();
      dio.interceptors.add(AppInterceptor());
      dio.httpClientAdapter = _Status(status);
      return dio;
    }

    test('a refused session signs out and leaves a note', () async {
      final dio = await dioAnswering(401);
      await expectLater(dio.get('sync/pull'), throwsA(isA<DioException>()));
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(await SecureStore.read(SecureKeys.token), isNull);
      expect(HiveStorage.get(HiveKeys.sessionExpired), true);
    });

    test('a wrong password does neither', () async {
      final dio = await dioAnswering(401);
      await expectLater(
          dio.put('users/change-password', data: {}), throwsA(isA<DioException>()));
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(await SecureStore.read(SecureKeys.token), 'tok');
      expect(HiveStorage.get(HiveKeys.sessionExpired), isNot(true));
    });
  });
}

class _CountingApi implements SyncApi {
  int pushes = 0;
  @override
  Future<Map<String, dynamic>> push(List<Map<String, dynamic>> changes) async {
    pushes++;
    return {};
  }

  @override
  Future<Map<String, dynamic>> pull(String since, int limit,
          {String? until, Map<String, dynamic> cursors = const {}, List<String>? tables}) async =>
      {'changes': {}, 'has_more': false, 'watermark': '2026-06-01T00:00:00Z'};
}

/// Answers every request with a fixed status.
class _Status implements HttpClientAdapter {
  _Status(this.status);
  final int status;
  @override
  void close({bool force = false}) {}
  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream,
          Future<void>? cancelFuture) async =>
      ResponseBody.fromString('{"error":"nope"}', status,
          headers: {Headers.contentTypeHeader: ['application/json']});
}
