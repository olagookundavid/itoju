import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:itoju_mobile/data/account_service.dart';
import 'package:itoju_mobile/data/db/app_database.dart';
import 'package:itoju_mobile/data/models/bowel_model.dart';
import 'package:itoju_mobile/data/providers.dart';
import 'package:itoju_mobile/features/metrics/widgets/bowel_list.dart';
import 'package:toastification/toastification.dart';

class _Account extends AccountService {
  @override
  Future<String> deterministicNamespaceId() async => 'acct';
}

void main() {
  late AppDatabase db;
  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<void> pumpNewCard(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1125, 4800);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 0.55;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        accountServiceProvider.overrideWithValue(_Account()),
      ],
      child: ScreenUtilInit(
        designSize: const Size(375, 812),
        builder: (_, __) => ToastificationWrapper(
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: BowelList(
                  isNew: true,
                  date: '2026-05-01',
                  bowelModel:
                      BowelModel(id: null, time: '', pain: 0, tags: const [], type: 0),
                ),
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> done(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  }

  testWidgets('a new card opens ready to fill in, with the time already set',
      (tester) async {
    await pumpNewCard(tester);
    expect(find.text('Bristol Stool type'), findsWidgets,
        reason: 'the form is open without a second tap on "+"');
    expect(find.textContaining(RegExp(r'\d{1,2}:\d{2}')), findsWidgets,
        reason: 'the time is not blank');
    await done(tester);
  });

  testWidgets('it will not save until a type is picked', (tester) async {
    await pumpNewCard(tester);
    // Any change makes the Create button appear.
    await tester.tap(find.text('Bloody Stool')); // a tag: it is not a type
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    // The refusal is what matters: nothing was saved. (The message itself shows
    // as a toast; it is covered by the toast being raised, not by its pixels.)
    expect(await db.select(db.bowelMetrics).get(), isEmpty);
    // With a type picked, the same Create saves.
    await tester.tap(find.text('type 4'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();
    final rows = await db.select(db.bowelMetrics).get();
    expect(rows, hasLength(1));
    expect(rows.single.type, 4);
    expect(rows.single.time, isNotEmpty, reason: 'saved with the time it was made');
    await done(tester);
  });
}
