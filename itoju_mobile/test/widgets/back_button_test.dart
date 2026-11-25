import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:itoju_mobile/features/widgets/back_button.dart';

void main() {
  Widget app(Widget home) => ScreenUtilInit(
        designSize: const Size(375, 812),
        builder: (_, __) => MaterialApp(home: home),
      );

  testWidgets('is hidden on a first screen, where popping would leave a black screen',
      (tester) async {
    await tester.pumpWidget(app(const Scaffold(body: CustomBackButton())));
    expect(find.byType(InkWell), findsNothing);
  });

  testWidgets('goes back when there is a screen to go back to', (tester) async {
    await tester.pumpWidget(app(Builder(
      builder: (context) => Scaffold(
        body: TextButton(
          onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (_) => const Scaffold(body: CustomBackButton()))),
          child: const Text('open'),
        ),
      ),
    )));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Back'), findsOneWidget);

    await tester.tap(find.byType(CustomBackButton));
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);
    expect(find.byType(CustomBackButton), findsNothing);
  });

  testWidgets('uses the onTap it is given, even with nothing to pop', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
        app(Scaffold(body: CustomBackButton(onTap: () => taps++))));
    await tester.tap(find.byType(CustomBackButton));
    expect(taps, 1);
  });

  testWidgets('is at least 48 by 48 so it is easy to hit', (tester) async {
    tester.view.physicalSize = const Size(720, 1280);
    tester.view.devicePixelRatio = 2; // a small, 360-wide phone
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app(Scaffold(body: CustomBackButton(onTap: () {}))));
    final size = tester.getSize(find.descendant(
        of: find.byType(CustomBackButton), matching: find.byType(Container)).first);
    expect(size.width, greaterThanOrEqualTo(48));
    expect(size.height, greaterThanOrEqualTo(48));
  });
}
