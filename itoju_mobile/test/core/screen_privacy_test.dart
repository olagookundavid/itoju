import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:itoju_mobile/core/Storage/storage_class.dart';
import 'package:itoju_mobile/core/auth/session.dart';
import 'package:itoju_mobile/core/helpers/screen_privacy.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async => Hive.openBox(HiveKeys.appBox, bytes: Uint8List(0)));
  tearDownAll(() => Hive.close());

  final calls = <MethodCall>[];
  setUp(() {
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(ScreenPrivacy.channel, (call) async {
      calls.add(call);
      return null;
    });
  });
  tearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(ScreenPrivacy.channel, null));

  test('asks the phone to hide, or show, the recent-apps preview', () async {
    await ScreenPrivacy.hideInRecents(true);
    await ScreenPrivacy.hideInRecents(false);
    expect(calls.map((c) => (c.method, c.arguments)),
        [('hideInRecents', true), ('hideInRecents', false)]);
  });

  test('switching App Lock on or off changes it straight away', () async {
    await Session.setAppLockEnabled(true);
    await Session.setAppLockEnabled(false);
    expect(calls.map((c) => c.arguments), [true, false]);
    expect(Session.isAppLockEnabled(), isFalse);
  });

  test('with no native side it does nothing and does not throw', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(ScreenPrivacy.channel, null);
    await ScreenPrivacy.hideInRecents(true);
  });

  test('a failure on the native side does not take the app down', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(ScreenPrivacy.channel, (call) async {
      throw PlatformException(code: 'boom');
    });
    await ScreenPrivacy.hideInRecents(true);
  });
}
