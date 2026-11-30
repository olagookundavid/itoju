import 'dart:ui';

import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';
import 'package:itoju_mobile/core/helpers/logger.dart';

/// Hands every uncaught error to [report]: errors from the Flutter framework
/// (build, layout, gestures) and from anywhere else in Dart (async code with
/// nobody listening). The previous handlers are kept, so errors still show in
/// the console while developing.
void installErrorHooks(
    void Function(Object error, StackTrace stack, {required bool fatal}) report) {
  final previousFlutter = FlutterError.onError;
  FlutterError.onError = (details) {
    previousFlutter?.call(details);
    report(details.exception, details.stack ?? StackTrace.empty, fatal: true);
  };

  final previousPlatform = PlatformDispatcher.instance.onError;
  PlatformDispatcher.instance.onError = (error, stack) {
    report(error, stack, fatal: true);
    return previousPlatform?.call(error, stack) ?? true;
  };
}

/// Sends crashes from release builds to Firebase Crashlytics, so a crash a
/// tester or user hits is no longer invisible. Debug runs are not reported.
/// Never throws: failing to set up reporting must not stop the app starting.
///
/// Crash reports hold the error, its stack trace and the phone model and Android
/// version, never anything the person logged.
Future<void> startCrashReporting({bool enabled = kReleaseMode}) async {
  try {
    final crashlytics = FirebaseCrashlytics.instance;
    await crashlytics.setCrashlyticsCollectionEnabled(enabled);
    if (!enabled) return;
    installErrorHooks((error, stack, {required fatal}) {
      crashlytics.recordError(error, stack, fatal: fatal);
    });
  } catch (e) {
    debugLog('crash reporting not started: $e');
  }
}
