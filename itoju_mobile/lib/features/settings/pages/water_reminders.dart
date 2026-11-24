import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:itoju_mobile/core/Storage/storage_class.dart';
import 'package:itoju_mobile/core/colors/colors.dart';
import 'package:itoju_mobile/data/daily_nudges.dart' show nudgeTimeLabel;
import 'package:itoju_mobile/data/water_reminders.dart';
import 'package:itoju_mobile/features/widgets/back_button.dart';
import 'package:itoju_mobile/features/widgets/custom_text.dart';
import 'package:itoju_mobile/features/widgets/utills.dart';
import 'package:itoju_mobile/services/flush_bar_service.dart';
import 'package:itoju_mobile/services/reminder_coordinator.dart';
import 'package:permission_handler/permission_handler.dart';

/// Settings for the water reminders: a gentle nudge to drink through the day,
/// between a start and an end time the person picks.
class WaterRemindersPage extends ConsumerStatefulWidget {
  const WaterRemindersPage({super.key});

  @override
  ConsumerState<WaterRemindersPage> createState() => _WaterRemindersPageState();
}

class _WaterRemindersPageState extends ConsumerState<WaterRemindersPage>
    with WidgetsBindingObserver {
  late WaterPrefs _water = waterPrefsFromStorage();
  bool? _allowed; // null until checked

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkPermission();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Coming back from the phone's settings: re-check, and schedule if now allowed.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkPermission().then((_) => ref.read(reminderCoordinatorProvider).refresh());
    }
  }

  Future<void> _checkPermission() async {
    final ok = await ref.read(reminderCoordinatorProvider).notificationsAllowed;
    if (mounted) setState(() => _allowed = ok);
  }

  Future<void> _turnOn() async {
    final ok = await ref.read(reminderCoordinatorProvider).enableNotifications();
    if (!mounted) return;
    setState(() => _allowed = ok);
    if (!ok) {
      // The system only asks once; after a refusal the person has to use Settings.
      getAlert('Notifications are blocked. Opening your phone settings so you can allow them.');
      try {
        await openAppSettings();
      } catch (_) {
        // No settings screen to open (unsupported platform): the message above stands.
      }
    }
  }

  /// Saves the choice, then rebuilds the schedule so it applies straight away.
  /// Switching it on is the moment to ask for permission if needed; switching it
  /// off, or changing a time, never pops a prompt.
  Future<void> _saveWater(WaterPrefs next) async {
    final turnedOn = next.on && !_water.on;
    setState(() => _water = next);
    await HiveStorage.put(HiveKeys.waterOn, next.on);
    await HiveStorage.put(HiveKeys.waterStartMinutes, next.startMinutes);
    await HiveStorage.put(HiveKeys.waterEndMinutes, next.endMinutes);
    await HiveStorage.put(HiveKeys.waterIntervalMinutes, next.intervalMinutes);
    final coordinator = ref.read(reminderCoordinatorProvider);
    if (turnedOn) {
      await coordinator.enableNotifications();
      await _checkPermission();
    } else {
      await coordinator.refresh();
    }
  }

  Future<void> _pickTime(int current, void Function(int minutes) apply) async {
    final picked = await showTimePicker(
        context: context,
        initialTime: TimeOfDay(hour: current ~/ 60, minute: current % 60));
    if (picked != null) apply(picked.hour * 60 + picked.minute);
  }

  Widget _permissionBanner() => Container(
        width: double.infinity,
        margin: EdgeInsets.only(bottom: 12.h),
        padding: EdgeInsets.all(12.w),
        decoration: BoxDecoration(
          color: const Color(0xffFFF1F0),
          borderRadius: BorderRadius.circular(10.r),
        ),
        child: Row(children: [
          const Icon(Icons.notifications_off_outlined, color: Color(0xffD72727)),
          10.pw,
          Expanded(
            child: Text('Notifications are off, so water reminders will not appear.',
                style: TextStyle(fontSize: 12.sp, color: AppColors.textGrey)),
          ),
          TextButton(onPressed: _turnOn, child: const Text('Turn on')),
        ]),
      );

  Widget _waterCard() {
    final count = waterTimes(_water.copyWith(on: true)).length;
    return Container(
      margin: EdgeInsets.only(bottom: 12.h),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12.r),
        border: Border.all(color: AppColors.alt_border_grey),
      ),
      child: Column(children: [
        SwitchListTile(
          key: const Key('waterSwitch'),
          contentPadding: EdgeInsets.fromLTRB(14.w, 4.h, 8.w, 0),
          activeThumbColor: AppColors.primaryColorPurple,
          title: Text('Water reminders',
              style: TextStyle(
                  fontSize: 15.sp,
                  fontWeight: FontWeight.w700,
                  color: _water.on ? AppColors.primaryColorPurple : AppColors.hintGrey)),
          subtitle: Padding(
            padding: EdgeInsets.only(top: 4.h),
            child: Text('A gentle nudge to drink water through the day.',
                style: TextStyle(fontSize: 12.sp, color: AppColors.textGrey, height: 1.4)),
          ),
          value: _water.on,
          onChanged: (v) => _saveWater(_water.copyWith(on: v)),
        ),
        if (_water.on)
          Padding(
            padding: EdgeInsets.fromLTRB(14.w, 0, 14.w, 12.h),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Wrap(spacing: 4.w, children: [
                TextButton.icon(
                  key: const Key('waterStart'),
                  onPressed: () => _pickTime(_water.startMinutes, (m) {
                    if (m >= _water.endMinutes) {
                      getAlert('Pick a start time before the end time.');
                      return;
                    }
                    _saveWater(_water.copyWith(startMinutes: m));
                  }),
                  icon: const Icon(Icons.schedule, size: 18),
                  label: Text('From ${nudgeTimeLabel(_water.startMinutes)}'),
                ),
                TextButton.icon(
                  key: const Key('waterEnd'),
                  onPressed: () => _pickTime(_water.endMinutes, (m) {
                    if (m <= _water.startMinutes) {
                      getAlert('Pick an end time after the start time.');
                      return;
                    }
                    _saveWater(_water.copyWith(endMinutes: m));
                  }),
                  icon: const Icon(Icons.schedule, size: 18),
                  label: Text('Until ${nudgeTimeLabel(_water.endMinutes)}'),
                ),
              ]),
              Wrap(spacing: 8.w, children: [
                for (final m in kWaterIntervals)
                  ChoiceChip(
                    key: Key('waterInterval$m'),
                    label: Text(waterIntervalLabel(m)),
                    selected: _water.intervalMinutes == m,
                    selectedColor: AppColors.opaquePurple,
                    onSelected: (_) => _saveWater(_water.copyWith(intervalMinutes: m)),
                  ),
              ]),
              4.ph,
              Text('$count reminder${count == 1 ? '' : 's'} a day',
                  key: const Key('waterCount'),
                  style: TextStyle(fontSize: 11.sp, color: AppColors.hintGrey)),
            ]),
          ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: EdgeInsets.all(14.w),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  const CustomBackButton(),
                  8.pw,
                  CustomText('Water reminders',
                      fontSize: 18.sp,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primaryColorPurple),
                ]),
                12.ph,
                if (_allowed == false) _permissionBanner(),
                _waterCard(),
                Text(
                    'These reminders repeat every day at the times above and never '
                    'mention your health, so they are safe on a locked screen. '
                    'Not seeing them? Check Daily Check-ins for a test note and '
                    'battery tips.',
                    style: TextStyle(fontSize: 11.sp, color: AppColors.hintGrey, height: 1.4)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
