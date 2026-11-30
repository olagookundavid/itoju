import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:itoju_mobile/core/Storage/storage_class.dart';
import 'package:itoju_mobile/data/db/app_database.dart';
import 'package:itoju_mobile/data/models/bowel_model.dart';
import 'package:itoju_mobile/data/providers.dart';
import 'package:itoju_mobile/data/repositories/bowel_repository.dart';
import 'package:itoju_mobile/features/auth/widgets/account_switch_dialog.dart';
import 'package:itoju_mobile/features/widgets/backup_first.dart';
import 'package:itoju_mobile/sync/sync_engine.dart';

class _Api implements SyncApi {
  _Api({this.fail = false});
  final bool fail;
  int pushes = 0;
  @override
  Future<Map<String, dynamic>> push(List<Map<String, dynamic>> changes) async {
    pushes++;
    if (fail) throw StateError('offline');
    return {};
  }

  @override
  Future<Map<String, dynamic>> pull(String since, int limit,
      {String? until, Map<String, dynamic> cursors = const {}, List<String>? tables}) async {
    if (fail) throw StateError('offline');
    return {'changes': {}, 'has_more': false, 'watermark': '2026-06-01T00:00:00Z'};
  }
}

void main() {
  setUpAll(() async => Hive.openBox(HiveKeys.appBox, bytes: Uint8List(0)));
  tearDownAll(() => Hive.close());

  late AppDatabase db;
  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    FlutterSecureStorage.setMockInitialValues({
      'token': 'tok',
      'bound_server_user_id': 'server-1',
      'current_server_user_id': 'server-1',
    });
  });
  tearDown(() => db.close());

  /// Pumps a button that runs [offerBackupFirst]; [result] gets its answer.
  Future<ProviderContainer> pump(WidgetTester tester, _Api api,
      {required List<bool> result, bool pending = true}) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        syncApiProvider.overrideWithValue(api),
      ],
      child: MaterialApp(
        home: Consumer(
          builder: (context, ref, _) => Scaffold(
            body: TextButton(
              onPressed: () async => result.add(await offerBackupFirst(context, ref)),
              child: const Text('erase'),
            ),
          ),
        ),
      ),
    ));
    final container = ProviderScope.containerOf(tester.element(find.text('erase')));
    if (pending) {
      await container.read(bowelRepositoryProvider).create('2026-05-01',
          BowelModel(time: '08:00', tags: const [], type: 3, pain: 0.1));
    }
    await tester.tap(find.text('erase'));
    await tester.pumpAndSettle();
    return container;
  }

  Future<void> done(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  }

  testWidgets('nothing waiting to be backed up: carries straight on', (tester) async {
    final result = <bool>[];
    await pump(tester, _Api(), result: result, pending: false);
    expect(find.text('Some entries are not backed up'), findsNothing);
    expect(result, [true]);
    await done(tester);
  });

  testWidgets('not signed in: there is no backup to offer, so it carries on', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final result = <bool>[];
    await pump(tester, _Api(), result: result);
    expect(find.text('Some entries are not backed up'), findsNothing);
    expect(result, [true]);
    await done(tester);
  });

  testWidgets('unsaved entries: asks, and Cancel stops the erase', (tester) async {
    final result = <bool>[];
    final api = _Api();
    await pump(tester, api, result: result);
    expect(find.text('Some entries are not backed up'), findsOneWidget);
    await tester.tap(find.byKey(const Key('backupFirstCancel')));
    await tester.pumpAndSettle();
    expect(result, [false]);
    expect(api.pushes, 0);
    await done(tester);
  });

  testWidgets('Back up first backs up, then lets the erase go ahead', (tester) async {
    final result = <bool>[];
    final api = _Api();
    await pump(tester, api, result: result);
    await tester.tap(find.byKey(const Key('backupFirstBackup')));
    await tester.pumpAndSettle();
    expect(api.pushes, greaterThan(0));
    expect(result, [true]);
    await done(tester);
  });

  testWidgets('a failed backup does not erase unless the person says so', (tester) async {
    final result = <bool>[];
    await pump(tester, _Api(fail: true), result: result);
    await tester.tap(find.byKey(const Key('backupFirstBackup')));
    await tester.pumpAndSettle();
    expect(find.text("Couldn't back up"), findsOneWidget);
    await tester.tap(find.byKey(const Key('backupFailedCancel')));
    await tester.pumpAndSettle();
    expect(result, [false]);
    await done(tester);
  });

  testWidgets('a failed backup can still be erased anyway, on purpose', (tester) async {
    final result = <bool>[];
    await pump(tester, _Api(fail: true), result: result);
    await tester.tap(find.byKey(const Key('backupFirstBackup')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('backupFailedErase')));
    await tester.pumpAndSettle();
    expect(result, [true]);
    await done(tester);
  });

  testWidgets('Erase without backing up goes ahead', (tester) async {
    final result = <bool>[];
    final api = _Api();
    await pump(tester, api, result: result);
    await tester.tap(find.byKey(const Key('backupFirstSkip')));
    await tester.pumpAndSettle();
    expect(result, [true]);
    expect(api.pushes, 0);
    await done(tester);
  });

  group('the "Different account" prompt', () {
    Future<void> show(WidgetTester tester, {required bool pending}) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          syncApiProvider.overrideWithValue(_Api()),
        ],
        child: ScreenUtilInit(
          designSize: const Size(375, 812),
          builder: (_, __) => MaterialApp(
            home: Consumer(
              builder: (context, ref, _) => Scaffold(
                body: TextButton(
                  onPressed: () => showAccountSwitchDialog(context, ref),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ));
      if (pending) {
        final c = ProviderScope.containerOf(tester.element(find.text('open')));
        await c.read(bowelRepositoryProvider).create('2026-05-01',
            BowelModel(time: '08:00', tags: const [], type: 3, pain: 0.1));
      }
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    testWidgets('warns that unsaved entries will be lost, and how to keep them',
        (tester) async {
      await show(tester, pending: true);
      expect(find.textContaining('has not been backed up yet and will be lost'),
          findsOneWidget);
      expect(find.textContaining('sign back in to the previous account'), findsOneWidget);
      await done(tester);
    });

    testWidgets('says nothing extra when everything is backed up', (tester) async {
      await show(tester, pending: false);
      expect(find.textContaining('Different account'), findsOneWidget);
      expect(find.textContaining('not been backed up'), findsNothing);
      await done(tester);
    });
  });
}
