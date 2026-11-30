import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:itoju_mobile/features/widgets/click_text.dart';
import 'package:itoju_mobile/features/widgets/custom_text.dart';

void main() {
  testWidgets('a size given as 14.sp is used as is, not scaled a second time',
      (tester) async {
    late double wanted;
    tester.view.physicalSize = const Size(720, 1280);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ScreenUtilInit(
      designSize: const Size(375, 812),
      builder: (context, _) {
        wanted = 14.sp;
        return MaterialApp(home: Scaffold(body: CustomText('Hello', fontSize: 14.sp)));
      },
    ));
    final used = tester.widget<Text>(find.byType(Text)).style!.fontSize!;
    expect(used, closeTo(wanted, 1e-9));
    expect(used, greaterThan(12), reason: 'it used to shrink to about 11 on a small phone');
  });

  testWidgets('with no size it is 27.sp', (tester) async {
    late double wanted;
    tester.view.physicalSize = const Size(720, 1280);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ScreenUtilInit(
      designSize: const Size(375, 812),
      builder: (context, _) {
        wanted = 27.sp;
        return const MaterialApp(home: Scaffold(body: CustomText('Hello')));
      },
    ));
    expect(tester.widget<Text>(find.byType(Text)).style!.fontSize!, closeTo(wanted, 1e-9));
  });

  testWidgets('ClickText scales its plain number once', (tester) async {
    late double wanted;
    tester.view.physicalSize = const Size(720, 1280);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ScreenUtilInit(
      designSize: const Size(375, 812),
      builder: (context, _) {
        wanted = 14.sp;
        return const MaterialApp(
            home: Scaffold(body: ClickText('Tap', fontWeight: 400)));
      },
    ));
    expect(tester.widget<Text>(find.byType(Text)).style!.fontSize!, closeTo(wanted, 1e-9));
  });
}
