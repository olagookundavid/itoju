import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:itoju_mobile/core/Storage/storage_class.dart';
import 'package:itoju_mobile/core/colors/colors.dart';
import 'package:itoju_mobile/features/widgets/utills.dart';
import 'package:itoju_mobile/data/feature_spotlight.dart';
import 'package:itoju_mobile/data/repositories/reminder_repository.dart';
import 'package:itoju_mobile/data/repositories/tracked_metrics_repository.dart';
import 'package:itoju_mobile/features/home/notifer/getTrackedMetrics_notifier.dart';
import 'package:itoju_mobile/features/metrics/pages/blood_pressure.dart';
import 'package:itoju_mobile/features/metrics/pages/medication_reminders.dart';
import 'package:itoju_mobile/features/settings/pages/daily_checkins.dart';
import 'package:itoju_mobile/features/settings/pages/water_reminders.dart';
import 'package:itoju_mobile/services/reminder_coordinator.dart';

/// True while the Home water card still has something to say: it hasn't been
/// dismissed or acted on, and water reminders are not already on.
bool waterCardWaiting() =>
    HiveStorage.get(HiveKeys.waterCardSeen) != true && !waterPrefsFromStorage().on;

/// The look all the Home "have you tried" cards share.
class _PromoCard extends StatelessWidget {
  const _PromoCard({
    required this.title,
    required this.body,
    required this.cta,
    required this.onAct,
    required this.onDismiss,
    required this.actKey,
    required this.dismissKey,
  });

  final String title;
  final String body;
  final String cta;
  final VoidCallback onAct;
  final VoidCallback onDismiss;
  final Key actKey;
  final Key dismissKey;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: EdgeInsets.only(top: 16.h),
      padding: EdgeInsets.fromLTRB(14.w, 10.h, 6.w, 12.h),
      decoration: BoxDecoration(
        color: AppColors.opaquePurple,
        borderRadius: BorderRadius.circular(16.r),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(
              child: Text(title,
                  style: TextStyle(
                      fontSize: 14.sp,
                      fontWeight: FontWeight.w800,
                      color: AppColors.primaryColorPurple)),
            ),
            IconButton(
              key: dismissKey,
              tooltip: 'Dismiss',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.close, size: 18),
              onPressed: onDismiss,
            ),
          ]),
          Padding(
            padding: EdgeInsets.only(right: 8.w),
            child: Text(body,
                style: TextStyle(fontSize: 12.sp, color: AppColors.textGrey, height: 1.3)),
          ),
          10.ph,
          FilledButton(
            key: actKey,
            style: FilledButton.styleFrom(
                backgroundColor: AppColors.primaryColorPurple, foregroundColor: Colors.white),
            onPressed: onAct,
            child: Text(cta),
          ),
        ],
      ),
    );
  }
}

/// "Are you drinking enough water?" - introduces the water reminders (app 1.4.1)
/// and opens their setting. Dismissing it, or acting on it, hides it for good; it
/// is also gone once the reminders are on.
class WaterCard extends StatefulWidget {
  const WaterCard({super.key});

  @override
  State<WaterCard> createState() => _WaterCardState();
}

class _WaterCardState extends State<WaterCard> {
  late bool _hidden = !waterCardWaiting();

  void _dismiss() {
    HiveStorage.put(HiveKeys.waterCardSeen, true);
    setState(() => _hidden = true);
  }

  void _open() {
    _dismiss();
    Navigator.push(context, MaterialPageRoute(builder: (_) => const WaterRemindersPage()));
  }

  @override
  Widget build(BuildContext context) {
    if (_hidden) return const SizedBox.shrink();
    return _PromoCard(
      title: 'New: water reminders',
      body: 'Are you drinking enough water? Get a gentle nudge through the day, '
          'at the times you choose.',
      cta: 'Set up water reminders',
      onAct: _open,
      onDismiss: _dismiss,
      actKey: const Key('waterCardSetUp'),
      dismissKey: const Key('waterCardDismiss'),
    );
  }
}

/// Which features the person already uses, so the spotlight skips them.
Future<Set<AppFeature>> usedFeatures(WidgetRef ref) async {
  final used = <AppFeature>{};
  if (waterPrefsFromStorage().on) used.add(AppFeature.water);
  final nudges = nudgePrefsFromStorage();
  if (nudges.morningOn || nudges.eveningOn) used.add(AppFeature.checkins);
  if ((await ref.read(reminderRepositoryProvider).getAll()).isNotEmpty) {
    used.add(AppFeature.medReminders);
  }
  final tracked = await ref.read(trackedMetricsRepositoryProvider).getSelected();
  if (tracked.any((m) => m.name == 'Blood Pressure')) used.add(AppFeature.bloodPressure);
  return used;
}

/// Once every 30 days, points at one feature the person has not used yet.
///
/// The 30 days start the first time this is built, so nobody sees it in their
/// first month. After that it stays until it is dismissed or acted on, which
/// restarts the clock; it never shows a feature already in use, or one the water
/// card is already promoting.
class FeatureSpotlightCard extends ConsumerStatefulWidget {
  const FeatureSpotlightCard({super.key});

  @override
  ConsumerState<FeatureSpotlightCard> createState() => _FeatureSpotlightCardState();
}

class _FeatureSpotlightCardState extends ConsumerState<FeatureSpotlightCard> {
  AppFeature? _feature;

  @override
  void initState() {
    super.initState();
    _decide();
  }

  Future<void> _decide() async {
    final last = HiveStorage.get(HiveKeys.spotlightLastAt);
    final now = DateTime.now();
    if (last is! int) {
      // First time: the clock starts now.
      await HiveStorage.put(HiveKeys.spotlightLastAt, now.millisecondsSinceEpoch);
      return;
    }
    try {
      final used = await usedFeatures(ref);
      final pick = pickSpotlight(
        used: used,
        now: now,
        lastShown: DateTime.fromMillisecondsSinceEpoch(last),
        lastFeature: featureByName(HiveStorage.get(HiveKeys.spotlightLastFeature)),
        hidden: {if (waterCardWaiting()) AppFeature.water},
      );
      if (mounted && pick != null) setState(() => _feature = pick);
    } catch (_) {
      // A card about features is never worth an error: just show nothing.
    }
  }

  /// Restarts the 30-day clock and remembers what was shown.
  void _done(AppFeature f) {
    HiveStorage.put(HiveKeys.spotlightLastAt, DateTime.now().millisecondsSinceEpoch);
    HiveStorage.put(HiveKeys.spotlightLastFeature, f.name);
    setState(() => _feature = null);
  }

  Future<void> _act(AppFeature f) async {
    _done(f);
    switch (f) {
      case AppFeature.water:
        // The water card has nothing more to say either.
        await HiveStorage.put(HiveKeys.waterCardSeen, true);
        if (!mounted) return;
        Navigator.push(context, MaterialPageRoute(builder: (_) => const WaterRemindersPage()));
      case AppFeature.checkins:
        Navigator.push(context, MaterialPageRoute(builder: (_) => const DailyCheckinsPage()));
      case AppFeature.medReminders:
        Navigator.push(
            context, MaterialPageRoute(builder: (_) => const MedicationRemindersPage()));
      case AppFeature.bloodPressure:
        final repo = ref.read(trackedMetricsRepositoryProvider);
        final catalog = await repo.getCatalog();
        final bp = catalog.where((m) => m.name == 'Blood Pressure');
        if (bp.isNotEmpty) await repo.add(bp.first.id!);
        // The middle tab keeps its own list; refresh it so BP shows there too.
        ref.read(getUserMetricsProvider.notifier).getGetUserMetrics();
        if (!mounted) return;
        Navigator.push(
            context, MaterialPageRoute(builder: (_) => BloodPressurePage(DateTime.now())));
    }
  }

  @override
  Widget build(BuildContext context) {
    final f = _feature;
    if (f == null) return const SizedBox.shrink();
    final blurb = kFeatureBlurbs[f]!;
    return KeyedSubtree(
      key: const Key('spotlightCard'),
      child: _PromoCard(
        title: 'Have you tried ${blurb.title.toLowerCase()}?',
        body: blurb.body,
        cta: blurb.cta,
        onAct: () => _act(f),
        onDismiss: () => _done(f),
        actKey: const Key('spotlightAct'),
        dismissKey: const Key('spotlightDismiss'),
      ),
    );
  }
}
