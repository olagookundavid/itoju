import 'package:flutter/services.dart';
import 'package:itoju_mobile/core/helpers/logger.dart';

/// Hides the app's contents from the recent-apps preview while App Lock is on.
/// Screenshots stay allowed. Best effort: where there is no native side (iOS for
/// now, or tests) it quietly does nothing.
class ScreenPrivacy {
  static const MethodChannel channel = MethodChannel('itoju/screen_privacy');

  static Future<void> hideInRecents(bool hide) async {
    try {
      await channel.invokeMethod<void>('hideInRecents', hide);
    } on MissingPluginException {
      // No native handler on this platform.
    } catch (e) {
      debugLog('screen privacy not applied: $e');
    }
  }
}
