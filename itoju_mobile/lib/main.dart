// ignore_for_file: non_constant_identifier_names

import 'package:fast_cached_network_image/fast_cached_network_image.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:itoju_mobile/core/auth/session.dart';
import 'package:itoju_mobile/core/helpers/screen_privacy.dart';
import 'package:itoju_mobile/features/auth/pages/app_lock.dart';
import 'package:itoju_mobile/features/auth/pages/auth_gate.dart';
import 'package:itoju_mobile/core/Storage/storage_class.dart';
import 'package:itoju_mobile/data/repositories/settings_repository.dart';
import 'package:itoju_mobile/core/helpers/logger.dart';
import 'package:itoju_mobile/services/crash_reporting.dart';
import 'package:itoju_mobile/services/reminder_coordinator.dart';
import 'package:itoju_mobile/services/streak_celebrator.dart';
import 'package:itoju_mobile/firebase_options.dart';
import 'package:itoju_mobile/sync/backup_soon.dart';
import 'package:itoju_mobile/sync/online_tasks.dart';
import 'package:itoju_mobile/sync/purchase_service.dart';
import 'package:itoju_mobile/sync/sync_scheduler.dart';
import 'package:toastification/toastification.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Firebase is only needed for Google sign-in and crash reports: if it cannot
  // start, the app still works (it is local-first), so don't die on the splash.
  var firebaseReady = false;
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
    firebaseReady = true;
  } catch (e) {
    debugLog('Firebase did not start: $e');
  }
  if (firebaseReady) await startCrashReporting();
  await Hive.initFlutter();
  await Hive.openBox(HiveKeys.appBox);
  // App Lock is on by default; keep health entries out of the recent-apps preview.
  await ScreenPrivacy.hideInRecents(Session.isAppLockEnabled());
  await FastCachedImageConfig.init(clearCacheAfter: const Duration(days: 3));
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);

  runApp(const ProviderScope(child: MyApp()));
}

//Global Key
final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
final NavigatorKeyProvider = Provider<GlobalKey<NavigatorState>>((ref) {
  return navigatorKey;
});

class MyApp extends ConsumerStatefulWidget {
  const MyApp({super.key});

  @override
  ConsumerState<MyApp> createState() => _MyAppState();
}

class _MyAppState extends ConsumerState<MyApp> with WidgetsBindingObserver {
  DateTime? _backgroundedAt;
  bool _lockShowing = false;

  // Re-lock the app if it was backgrounded longer than this (WhatsApp-style).
  static const _lockAfter = Duration(minutes: 15);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Configure IAP (no-op unless RC_API_KEY is provided) and start the
    // connectivity-regained sync trigger.
    ref.read(purchaseServiceProvider).configure();
    ref.read(syncSchedulerProvider).start();
    // A few minutes after the person logs something, back it up.
    ref.read(backupSoonProvider).start();
    // 1.1 -> 1.2: convert whole-number inches / pounds into the new cm / kg
    // columns once (needs the unit from Hive, which the DB upgrade can't see).
    ref
        .read(settingsRepositoryProvider)
        .migrateLegacyBodyUnits(
          heightUnit: HiveStorage.get(HiveKeys.heightMetric),
          weightUnit: HiveStorage.get(HiveKeys.weightMetric),
        )
        .catchError((Object _) {});
    // Attempt a sync on launch (no-op unless authenticated + entitled).
    WidgetsBinding.instance.addPostFrameCallback((_) => _triggerSync());
    // Medication reminders: keep the phone's scheduled notifications equal to the
    // saved reminders. Never throws into the UI - reminders are a convenience.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(reminderCoordinatorProvider).start().catchError((Object _) {});
      // In-app "N-day streak" message on the first log of the day.
      ref.read(streakCelebratorProvider).start().catchError((Object _) {});
    });
  }

  void _triggerSync() {
    // Fire-and-forget; runs the online-tasks registry (health sync, resources
    // refresh, …) — each task applies its own gating/guards internally.
    runOnlineTasks(ref.read);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _backgroundedAt = DateTime.now();
    } else if (state == AppLifecycleState.resumed) {
      _maybeLock();
      _triggerSync();
      // Timezone / daylight-saving or notification settings may have changed.
      ref.read(reminderCoordinatorProvider)
        ..refreshLiveQueries()
        ..refresh();
      // Something logged while away (e.g. "Mark as taken") is celebrated now.
      ref.read(streakCelebratorProvider).check();
    }
  }

  Future<void> _maybeLock() async {
    if (_lockShowing) return;
    final bg = _backgroundedAt;
    if (bg == null || DateTime.now().difference(bg) < _lockAfter) return;
    // App-lock protects local health data, which exists without an account, so
    // it no longer depends on having a session token.
    if (!Session.isAppLockEnabled()) return;
    final nav = navigatorKey.currentState;
    if (nav == null) return;
    _lockShowing = true;
    await nav.push(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => AppLockScreen(
        onUnlocked: () => navigatorKey.currentState?.pop(),
      ),
    ));
    _lockShowing = false;
  }

  @override
  Widget build(BuildContext context) {
    return ScreenUtilInit(
        useInheritedMediaQuery: true,
        minTextAdapt: true,
        designSize: const Size(375, 812),
        builder: (context, _) => GestureDetector(
              onTap: () {
                unfocus();
              },
              child: ToastificationWrapper(
                child: MaterialApp(
                  navigatorKey: navigatorKey,
                  initialRoute: '/',
                  routes: {
                    '/': (context) => const AuthGate(),
                  },
                  debugShowCheckedModeBanner: false,
                  title: 'Itoju Health',
                  theme: ThemeData(
                    fontFamily: 'Axiforma',
                    colorScheme:
                        ColorScheme.fromSeed(seedColor: Colors.deepPurple),
                    useMaterial3: true,
                  ),
                ),
              ),
            ));
  }
}

void unfocus() {
  FocusManager.instance.primaryFocus?.unfocus();
}
