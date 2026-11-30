import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:intl/intl.dart';
import 'package:itoju_mobile/core/Storage/storage_class.dart';
import 'package:itoju_mobile/data/account_service.dart';
import 'package:itoju_mobile/data/db/app_database.dart';
import 'package:itoju_mobile/data/providers.dart';
import 'package:itoju_mobile/data/repositories/menses_repository.dart';
import 'package:itoju_mobile/features/menses/menses_page.dart';
import 'package:itoju_mobile/features/menses/menses_rules.dart';
import 'package:itoju_mobile/features/menses/notifiers/menses_notifier.dart';
import 'package:toastification/toastification.dart';

class _Account extends AccountService {
  @override
  Future<String> deterministicNamespaceId() async => 'acct';
}

void main() {
  group('isFutureDay', () {
    final now = DateTime(2026, 11, 30, 15, 30);
    test('tomorrow and later are future', () {
      expect(isFutureDay('2026-12-01', now), isTrue);
      expect(isFutureDay('2027-01-01', now), isTrue);
    });
    test('today, whatever the time, is not', () {
      expect(isFutureDay('2026-11-30', now), isFalse);
      expect(isFutureDay('2026-11-30', DateTime(2026, 11, 30, 0, 0, 1)), isFalse);
    });
    test('the past is not', () {
      expect(isFutureDay('2026-11-29', now), isFalse);
    });
    test('something that is not a date is not blocked', () {
      expect(isFutureDay('', now), isFalse);
      expect(isFutureDay('nope', now), isFalse);
    });
  });

  group('delete warning', () {
    Future<void> open(WidgetTester tester, void Function(bool?) got) async {
      tester.view.physicalSize = const Size(1125, 2436);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      // The test font is about twice as wide as a real one; scale text to match.
      tester.platformDispatcher.textScaleFactorTestValue = 0.55;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(ScreenUtilInit(
        designSize: const Size(375, 812),
        builder: (_, __) => MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async => got(await deleteMenses(
                    context,
                    PeriodModel(
                        id: 'd',
                        cycleId: 'c',
                        date: '2026-11-01',
                        isPeriod: true,
                        isOvulation: false,
                        flow: 1,
                        pain: 0,
                        tags: const [],
                        cmq: ''))),
                child: const Text('bin'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('bin'));
      await tester.pumpAndSettle();
    }

    testWidgets('says it removes the whole cycle, and how to fix just one day',
        (tester) async {
      await open(tester, (_) {});
      expect(find.text('Delete the whole cycle?'), findsOneWidget);
      expect(find.textContaining('whole cycle this day belongs to'), findsOneWidget);
      expect(find.textContaining('Not a period day'), findsOneWidget);
    });

    testWidgets('closing it by tapping outside is not a yes', (tester) async {
      bool? answer = true;
      await open(tester, (v) => answer = v);
      await tester.tapAt(const Offset(2, 2));
      await tester.pumpAndSettle();
      expect(answer, isNot(true));
    });
  });

  group('Menses page', () {
    late AppDatabase db;
    setUpAll(() async => Hive.openBox(HiveKeys.appBox, bytes: Uint8List(0)));
    tearDownAll(() => Hive.close());
    setUp(() => db = AppDatabase(NativeDatabase.memory()));
    tearDown(() => db.close());

    /// A cycle that started on the 1st of this month, so day "1" is a period day
    /// that is never in the future.
    Future<String> startCycleOnTheFirst() async {
      final first = DateTime(DateTime.now().year, DateTime.now().month, 1);
      final iso = DateFormat('yyyy-MM-dd').format(first);
      await MensesRepository(db, _Account()).createCycle(iso, 28, 5);
      return iso;
    }

    Future<void> pump(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1125, 3600);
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
          builder: (_, __) =>
              const ToastificationWrapper(child: MaterialApp(home: MensesPage())),
        ),
      ));
      await tester.pumpAndSettle();
    }

    Future<void> done(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    }

    testWidgets('a period day can be taken back without deleting the cycle',
        (tester) async {
      final start = await startCycleOnTheFirst();
      await pump(tester);

      await tester.tap(find.text('1').first);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('notPeriodDay')), findsOneWidget);

      await tester.tap(find.byKey(const Key('notPeriodDay')));
      await tester.pumpAndSettle();

      final day = await (db.select(db.cycleDays)..where((t) => t.date.equals(start))).getSingle();
      expect(day.isPeriod, isFalse, reason: 'no longer a period day');
      expect(day.deletedAt, isNull, reason: 'the cycle and the day are still there');
      final all = await (db.select(db.cycleDays)..where((t) => t.deletedAt.isNull())).get();
      expect(all.length, greaterThan(1), reason: 'the rest of the cycle is untouched');
      expect(all.where((d) => d.isPeriod), isNotEmpty);
      await done(tester);
    });
  });
}
