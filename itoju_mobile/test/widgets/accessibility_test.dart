import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:itoju_mobile/core/colors/colors.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:intl/intl.dart';
import 'package:itoju_mobile/data/db/app_database.dart';
import 'package:itoju_mobile/data/ids.dart';
import 'package:itoju_mobile/data/providers.dart';
import 'package:itoju_mobile/features/home/notifer/metrics_status_notifier.dart';
import 'package:itoju_mobile/features/home/widgets/smiley_box.dart';
import 'package:itoju_mobile/features/home/widgets/syms_box.dart';

double _channel(int v) {
  final c = v / 255;
  return c <= 0.03928 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
}

double _luminance(Color c) {
  final argb = c.toARGB32();
  return 0.2126 * _channel((argb >> 16) & 0xff) +
      0.7152 * _channel((argb >> 8) & 0xff) +
      0.0722 * _channel(argb & 0xff);
}

double contrast(Color a, Color b) {
  final la = _luminance(a), lb = _luminance(b);
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

void main() {
  group('colours meet the 4.5:1 text contrast minimum', () {
    test('note text on its cream box', () {
      expect(contrast(AppColors.noteAmber, AppColors.splash_underlay),
          greaterThanOrEqualTo(4.5));
    });

    test('hint grey on white', () {
      expect(contrast(AppColors.hintGrey, Colors.white), greaterThanOrEqualTo(4.5));
    });
  });

  test('every mood face has a spoken name, best to worst', () {
    expect(kMoodLabels, hasLength(5));
    expect(kMoodLabels.toSet(), hasLength(5));
  });

  testWidgets('a mood face is announced with its name and whether it is chosen',
      (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(ScreenUtilInit(
      designSize: const Size(375, 812),
      builder: (_, __) => MaterialApp(
        home: Scaffold(
            body: Column(children: [
          SmileyBox(emotes: '🙂', onTap: () {}, isTapped: true),
          SmileyBox(emotes: '😢', onTap: () {}, isTapped: false),
        ])),
      ),
    ));
    expect(find.bySemanticsLabel('Mood: Happy'), findsOneWidget);
    expect(find.bySemanticsLabel('Mood: Very low'), findsOneWidget);
    // Chosen, a button, and still tappable by a screen-reader user.
    expect(
        tester.getSemantics(find.bySemanticsLabel('Mood: Happy')),
        containsSemantics(
            label: 'Mood: Happy',
            isButton: true,
            isSelected: true,
            hasSelectedState: true,
            hasTapAction: true));
    expect(
        tester.getSemantics(find.bySemanticsLabel('Mood: Very low')),
        containsSemantics(isSelected: false, hasSelectedState: true, hasTapAction: true));
    handle.dispose();
  });

  group('Home metric tiles say whether they are logged, not just by colour', () {
    late AppDatabase db;
    setUp(() => db = AppDatabase(NativeDatabase.memory()));
    tearDown(() => db.close());

    Future<void> pumpTiles(WidgetTester tester, {required bool symptomsLogged}) async {
      final today = DateFormat('yyyy-MM-dd').format(DateTime.now());
      if (symptomsLogged) {
        await db.into(db.symptomMetrics).insert(SymptomMetricsCompanion.insert(
              id: IdMinter.v7(),
              localUpdatedAt: DateTime.now(),
              symptomsId: 1,
              date: today,
              morningSeverity: const Value(0.5),
            ));
      }
      tester.view.physicalSize = const Size(1125, 2436);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      tester.platformDispatcher.textScaleFactorTestValue = 0.55;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: ScreenUtilInit(
          designSize: const Size(375, 812),
          builder: (_, __) => MaterialApp(
            home: Scaffold(
              body: Row(children: [
                Expanded(
                    child: SizedBox(
                        height: 180,
                        child: SyptomsBox(
                            metric: 'Symptoms', onTap: () {}, intialDate: DateTime.now()))),
                Expanded(
                    child: SizedBox(
                        height: 180,
                        child: SyptomsBox(
                            metric: 'Sleep', onTap: () {}, intialDate: DateTime.now()))),
              ]),
            ),
          ),
        ),
      ));
      final container = ProviderScope.containerOf(tester.element(find.byType(Row).first));
      await container.read(metricsStatusProvider.notifier).getMetricsStatus(today);
      await tester.pumpAndSettle();
    }

    testWidgets('a logged tile shows "Logged" and is announced as logged', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpTiles(tester, symptomsLogged: true);
      expect(find.text('Logged'), findsOneWidget, reason: 'only the Symptoms tile');
      expect(find.bySemanticsLabel('Symptoms, logged'), findsOneWidget);
      expect(find.bySemanticsLabel('Sleep, not logged yet'), findsOneWidget);
      expect(tester.getSemantics(find.bySemanticsLabel('Symptoms, logged')),
          containsSemantics(isButton: true, hasTapAction: true),
          reason: 'still openable with a screen reader');
      handle.dispose();
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('nothing says "Logged" when nothing is', (tester) async {
      await pumpTiles(tester, symptomsLogged: false);
      expect(find.text('Logged'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    });
  });
}
