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
import 'package:itoju_mobile/data/providers.dart';
import 'package:itoju_mobile/features/auth/pages/login.dart';
import 'package:itoju_mobile/features/widgets/backup_notice.dart';
import 'package:itoju_mobile/sync/sync_engine.dart';
import 'package:toastification/toastification.dart';

class _OkApi implements SyncApi {
  int pulls = 0;
  @override
  Future<Map<String, dynamic>> push(List<Map<String, dynamic>> changes) async => {};
  @override
  Future<Map<String, dynamic>> pull(String since, int limit,
      {String? until, Map<String, dynamic> cursors = const {}, List<String>? tables}) async {
    pulls++;
    return {'changes': {}, 'has_more': false, 'watermark': '2026-06-01T00:00:00Z'};
  }
}

void main() {
  setUpAll(() async => Hive.openBox(HiveKeys.appBox, bytes: Uint8List(0)));
  tearDownAll(() => Hive.close());

  late AppDatabase db;
  late _OkApi api;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    api = _OkApi();
    FlutterSecureStorage.setMockInitialValues({
      'token': 'tok',
      'bound_server_user_id': 'server-1',
      'current_server_user_id': 'server-1',
    });
    await HiveStorage.delete(HiveKeys.sessionExpired);
    await HiveStorage.delete(HiveKeys.lastSyncAt);
    await HiveStorage.delete(HiveKeys.syncCadence);
  });
  tearDown(() => db.close());

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1125, 2436);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 0.55;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        syncApiProvider.overrideWithValue(api),
      ],
      child: ScreenUtilInit(
        designSize: const Size(375, 812),
        builder: (_, __) => const ToastificationWrapper(
            child: MaterialApp(home: Scaffold(body: BackupNotice()))),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> done(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  }

  String ago(int days) => DateTime.now().subtract(Duration(days: days)).toIso8601String();

  testWidgets('says nothing when backups are fine', (tester) async {
    await HiveStorage.put(HiveKeys.lastSyncAt, ago(1));
    await pump(tester);
    expect(find.byKey(const Key('backupNotice')), findsNothing);
    await done(tester);
  });

  testWidgets('says nothing when signed out with no backups', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    await pump(tester);
    expect(find.byKey(const Key('backupNotice')), findsNothing);
    await done(tester);
  });

  testWidgets('says nothing for someone who has never backed up yet', (tester) async {
    await pump(tester);
    expect(find.byKey(const Key('backupNotice')), findsNothing);
    await done(tester);
  });

  testWidgets('tells someone whose session expired, and offers to sign in',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    await HiveStorage.put(HiveKeys.sessionExpired, true);
    await pump(tester);
    expect(find.textContaining('You were signed out'), findsOneWidget);
    expect(find.textContaining('safe on this phone'), findsOneWidget);

    await tester.tap(find.byKey(const Key('backupNoticeAction')));
    await tester.pumpAndSettle();
    expect(find.byType(SignInPage), findsOneWidget);
    await done(tester);
  });

  testWidgets('warns when the last backup is days old, and backs up on request',
      (tester) async {
    await HiveStorage.put(HiveKeys.lastSyncAt, ago(5));
    await pump(tester);
    expect(find.text('Your last backup was 5 days ago.'), findsOneWidget);

    await tester.tap(find.byKey(const Key('backupNoticeAction')));
    await tester.pumpAndSettle();

    expect(api.pulls, 1, reason: 'it really ran a backup');
    expect(find.byKey(const Key('backupNotice')), findsNothing);
    expect(HiveStorage.get(HiveKeys.lastSyncAt), isNot(ago(5)));
    await done(tester);
  });

  testWidgets('a person who chose weekly backups is not nagged after 5 days',
      (tester) async {
    await HiveStorage.put(HiveKeys.syncCadence, 'weekly');
    await HiveStorage.put(HiveKeys.lastSyncAt, ago(5));
    await pump(tester);
    expect(find.byKey(const Key('backupNotice')), findsNothing);
    await done(tester);
  });
}
