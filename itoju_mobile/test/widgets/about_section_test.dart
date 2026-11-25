import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:itoju_mobile/core/app_info.dart';
import 'package:itoju_mobile/features/settings/widgets/about_section.dart';

void main() {
  Future<void> pump(WidgetTester tester,
      {String privacy = '', String email = '', VoidCallback? onTerms}) async {
    await tester.pumpWidget(ScreenUtilInit(
      designSize: const Size(375, 812),
      builder: (_, __) => MaterialApp(
        home: Scaffold(
            body: AboutSection(
                onTerms: onTerms ?? () {}, privacyUrl: privacy, supportEmail: email)),
      ),
    ));
  }

  test('the version shown is the one in pubspec.yaml', () {
    final line = File('pubspec.yaml')
        .readAsLinesSync()
        .firstWhere((l) => l.startsWith('version:'));
    expect(line.trim(), 'version: $kAppVersion+$kAppBuild',
        reason: 'update lib/core/app_info.dart whenever pubspec.yaml changes version');
  });

  testWidgets('shows the version and build', (tester) async {
    await pump(tester);
    expect(find.text('Version'), findsOneWidget);
    expect(find.text('$kAppVersion ($kAppBuild)'), findsOneWidget);
  });

  testWidgets('Terms opens the terms', (tester) async {
    var opened = 0;
    await pump(tester, onTerms: () => opened++);
    await tester.tap(find.byKey(const Key('aboutTerms')));
    expect(opened, 1);
  });

  testWidgets('a policy or support address that is not set up is left out, not shown dead',
      (tester) async {
    await pump(tester);
    expect(find.byKey(const Key('aboutPrivacy')), findsNothing);
    expect(find.byKey(const Key('aboutSupport')), findsNothing);
  });

  testWidgets('with a policy and an address, both rows appear', (tester) async {
    await pump(tester, privacy: 'https://example.com/privacy', email: 'help@example.com');
    expect(find.byKey(const Key('aboutPrivacy')), findsOneWidget);
    expect(find.text('help@example.com'), findsOneWidget);
  });

  testWidgets('tapping the support row copies the address', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform,
        (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));
    await pump(tester, email: 'help@example.com');
    await tester.tap(find.byKey(const Key('aboutSupport')));
    await tester.pump();
    expect(copied, 'help@example.com');
    expect(find.text('Copied help@example.com'), findsOneWidget);
  });
}
