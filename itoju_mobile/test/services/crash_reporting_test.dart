import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:itoju_mobile/services/crash_reporting.dart';

void main() {
  late FlutterExceptionHandler? savedFlutter;
  late ErrorCallback? savedPlatform;

  setUp(() {
    savedFlutter = FlutterError.onError;
    savedPlatform = PlatformDispatcher.instance.onError;
  });
  tearDown(() {
    FlutterError.onError = savedFlutter;
    PlatformDispatcher.instance.onError = savedPlatform;
  });

  test('a Flutter framework error is reported, and the old handler still runs', () {
    var oldHandlerSaw = 0;
    FlutterError.onError = (_) => oldHandlerSaw++;
    final reported = <Object>[];
    installErrorHooks((e, s, {required fatal}) => reported.add(e));

    final stack = StackTrace.current;
    FlutterError.onError!(FlutterErrorDetails(exception: 'boom', stack: stack));

    expect(reported, ['boom']);
    expect(oldHandlerSaw, 1);
  });

  test('an uncaught async error is reported as handled', () {
    final reported = <(Object, bool)>[];
    installErrorHooks((e, s, {required fatal}) => reported.add((e, fatal)));

    final handled = PlatformDispatcher.instance.onError!('late failure', StackTrace.current);

    expect(handled, isTrue, reason: 'it is dealt with, so the app is not torn down');
    expect(reported, [('late failure', true)]);
  });

  test('a framework error with no stack is still reported', () {
    final stacks = <StackTrace>[];
    installErrorHooks((e, s, {required fatal}) => stacks.add(s));
    FlutterError.onError!(FlutterErrorDetails(exception: 'no stack'));
    expect(stacks, hasLength(1));
  });
}
