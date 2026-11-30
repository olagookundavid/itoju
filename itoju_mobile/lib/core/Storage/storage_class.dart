import 'dart:async';
import 'package:hive_flutter/hive_flutter.dart';

class HiveStorage {
  static final box = Hive.box(HiveKeys.appBox);

  static FutureOr<dynamic> put(dynamic key, dynamic value) async {
    return await box.put(key, value);
  }

  static dynamic get(String key) {
    return box.get(key);
  }

  static dynamic getAt(int key) {
    return box.getAt(key);
  }

  static Future<int> add(value) async {
    return await box.add(value);
  }

  static Future<int> clear() async {
    return await box.clear();
  }

  static Future<void> delete(value) async {
    return await box.delete(value);
  }

  static Future<void> putAll(Map<String, dynamic> entries) async {
    return await box.putAll(entries);
  }
}

class HiveKeys {
  static const appBox = 'appBox';
  static const token = 'token';
  static const userName = 'username';
  static const firstTime = 'firstTime';
  static const setMetrics = 'setMetrics';
  static const hideBal = 'hideBal';
  static const rememberMe = 'rememberMe';
  static const showBiometrics = 'biometrics';
  static const password = 'password';
  static const weightMetric = 'weightMetric';
  static const heightMetric = 'heightMetric';
  static const appLock = 'appLock';

  /// Medication reminders: show a generic notification (no medication name or
  /// dose) so nothing about the person's health appears on a lock screen.
  static const reminderHideNames = 'reminderHideNames';

  /// Daily check-ins (good morning / evening nudge): on by default, so an unset
  /// key means on. Times are minutes after midnight (defaults 7:00 and 18:00).
  static const nudgeMorningOn = 'nudgeMorningOn';
  static const nudgeMorningMinutes = 'nudgeMorningMinutes';
  static const nudgeEveningOn = 'nudgeEveningOn';
  static const nudgeEveningMinutes = 'nudgeEveningMinutes';

  /// The last day (yyyy-MM-dd) the in-app "N-day streak" message was shown, so
  /// it appears at most once a day.
  static const streakCelebratedOn = 'streakCelebratedOn';

  /// Set once the person dismisses (or acts on) the Home card introducing the
  /// daily check-ins (app 1.4).
  static const checkinCardSeen = 'checkinCardSeen';

  /// When the Home card was dismissed WITHOUT notifications being allowed it only
  /// hides for a few days (epoch milliseconds), then asks again.
  static const checkinCardSnoozedUntil = 'checkinCardSnoozedUntil';
  static const waterOn = 'waterOn';
  static const waterStartMinutes = 'waterStartMinutes';
  static const waterEndMinutes = 'waterEndMinutes';
  static const waterIntervalMinutes = 'waterIntervalMinutes';

  /// Set when the server refused the session token (it expired or was revoked)
  /// and the app signed the person out on its own, so Home and Settings can tell
  /// them backups have paused. Cleared on the next sign-in or sign-out.
  static const sessionExpired = 'sessionExpired';

  /// True while the signed-in account was created with Google: it has a random
  /// password the person never saw, so Change Password has nothing to change.
  static const signedInWithGoogle = 'signedInWithGoogle';

  /// Set once the person dismisses (or acts on) the Home card about water
  /// reminders (app 1.4.1).
  static const waterCardSeen = 'waterCardSeen';

  /// The monthly "have you tried this?" Home card: when it was last dismissed or
  /// acted on (epoch milliseconds; also where the 30-day clock starts), and which
  /// feature it showed, so the next one is a different feature.
  static const spotlightLastAt = 'spotlightLastAt';
  static const spotlightLastFeature = 'spotlightLastFeature';

  /// Set once the person dismisses (or acts on) the Home "what's new" card for
  /// blood pressure tracking and medication reminders (app 1.2).
  static const whatsNew12Seen = 'whatsNew12Seen';

  /// Local-first onboarding: the name the user gave before creating any account.
  /// Used to greet them and to prefill sign-up when they later enable sync.
  static const localName = 'localName';

  /// Where the user is in the first-launch flow. Written BEFORE navigating to
  /// the next step, so killing the app mid-flow always resumes at the right
  /// screen — the dashboard is reachable only once this is [OnboardingStage.done].
  /// (Supersedes the old boolean [firstTime], which is kept for migration.)
  static const onboardingStage = 'onboardingStage';

  /// Cached copy of the public resources list (JSON). Resources are free for
  /// everyone — even offline/anonymous users — so the last-fetched list is
  /// kept locally and refreshed whenever the app is online.
  static const resourcesCache = 'resourcesCache';

  /// Cached copy of the signed-in user's profile (JSON map). Lets profile
  /// screens and greetings render offline instead of showing null/blank;
  /// refreshed on every successful profile fetch, cleared on logout.
  static const profileCache = 'profileCache';

  /// The user's chosen avatar index (1-based, matches asset/avatars/N.png).
  /// Saved locally first so anonymous/offline users can pick an avatar without
  /// an authenticated server round-trip; pushed to the server best-effort when
  /// signed in.
  static const avatarPicNo = 'avatarPicNo';

  /// Cloud-sync cadence prefs (catch-up-on-open scheduling).
  static const syncCadence = 'syncCadence'; // off | daily | weekly | monthly
  static const syncDailyHour = 'syncDailyHour'; // hour-of-day for daily (0-23)
  static const lastSyncAt = 'lastSyncAt'; // ISO-8601 of last successful sync
}

/// Values of [HiveKeys.onboardingStage] — the resumable first-launch flow:
/// slides → auth choice → name step → setup (track metrics + conditions) → done.
class OnboardingStage {
  static const slides = 'slides'; // (or unset) still on the intro slides
  static const auth = 'auth'; // choosing sign up / log in / no account
  static const name = 'name'; // on the "What should we call you?" step
  // Name entered; now choosing what to track + diagnosed conditions. The
  // dashboard is reachable ONLY at [done], so a kill mid-setup resumes here.
  static const setup = 'setup';
  static const done = 'done'; // flow complete — app routes to the dashboard

  static String current() =>
      (HiveStorage.get(HiveKeys.onboardingStage) as String?) ?? slides;

  static Future<void> set(String stage) =>
      Future.value(HiveStorage.put(HiveKeys.onboardingStage, stage));

  static bool get isDone => current() == done;
}
