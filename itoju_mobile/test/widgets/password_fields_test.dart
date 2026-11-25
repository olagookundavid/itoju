import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:itoju_mobile/features/auth/pages/change_password.dart';
import 'package:itoju_mobile/features/auth/pages/create_new_password.dart';
import 'package:toastification/toastification.dart';

void main() {
  Future<void> pump(WidgetTester tester, Widget page) async {
    tester.view.physicalSize = const Size(1125, 2436);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 0.55;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(ProviderScope(
      child: ScreenUtilInit(
        designSize: const Size(375, 812),
        builder: (_, __) => ToastificationWrapper(child: MaterialApp(home: page)),
      ),
    ));
    await tester.pump();
  }

  List<bool> hidden(WidgetTester tester) =>
      tester.widgetList<EditableText>(find.byType(EditableText)).map((e) => e.obscureText).toList();

  testWidgets('Change Password hides all three passwords as they are typed',
      (tester) async {
    await pump(tester, const ChangePassword());
    expect(hidden(tester), [true, true, true]);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Create New Password hides both passwords as they are typed',
      (tester) async {
    await pump(tester, const CreateNewPassword());
    expect(hidden(tester), [true, true]);
    await tester.pumpWidget(const SizedBox());
  });
}
