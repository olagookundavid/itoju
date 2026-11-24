import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:itoju_mobile/features/onboarding/onbaording1.dart';
import 'package:itoju_mobile/features/onboarding/onboard3.dart';
import 'package:itoju_mobile/features/onboarding/onboarding2.dart';
import 'package:itoju_mobile/features/onboarding/onboarding_art.dart';

void main() {
  Future<void> pump(WidgetTester tester, Widget child, {bool reduceMotion = false}) async {
    tester.view.physicalSize = const Size(1125, 2436);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MediaQuery(
      data: MediaQueryData(
          size: const Size(375, 812), disableAnimations: reduceMotion),
      child: ScreenUtilInit(
        designSize: const Size(375, 812),
        builder: (_, __) => MaterialApp(home: Scaffold(body: child)),
      ),
    ));
  }

  Future<void> end(WidgetTester tester) async {
    // Replacing the tree stops the looping animation so no ticker is left.
    await tester.pumpWidget(const SizedBox());
  }

  for (final kind in OnboardingArtKind.values) {
    testWidgets('$kind draws at every point of its loop without errors', (tester) async {
      await pump(tester, SizedBox(width: 300, height: 340, child: OnboardingArt(kind)));
      // Step through a whole loop (the longest is 8 seconds).
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 250));
      }
      expect(tester.takeException(), isNull);
      await end(tester);
    });

    testWidgets('$kind keeps still when animations are turned off', (tester) async {
      await pump(tester, SizedBox(width: 300, height: 340, child: OnboardingArt(kind)),
          reduceMotion: true);
      await tester.pump();
      // Nothing is animating, so settling returns at once instead of timing out.
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await end(tester);
    });

    testWidgets('$kind describes itself to screen readers', (tester) async {
      final handle = tester.ensureSemantics();
      await pump(tester, SizedBox(width: 300, height: 340, child: OnboardingArt(kind)));
      await tester.pump();
      expect(
          find.byWidgetPredicate((w) =>
              w is Semantics && (w.properties.label ?? '').isNotEmpty && w.properties.image == true),
          findsOneWidget);
      handle.dispose();
      await end(tester);
    });
  }

  for (final (name, page, kind) in [
    ('first slide', const OnBoarding1(), OnboardingArtKind.symptoms),
    ('second slide', const OnBoarding2(), OnboardingArtKind.triggers),
    ('third slide', const OnBoarding3(), OnboardingArtKind.calm),
  ]) {
    testWidgets('the $name shows the animation and no photograph', (tester) async {
      await pump(tester, page);
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(Image), findsNothing);
      expect(find.byWidgetPredicate((w) => w is OnboardingArt && w.kind == kind),
          findsOneWidget);
      expect(tester.takeException(), isNull);
      await end(tester);
    });
  }
}
