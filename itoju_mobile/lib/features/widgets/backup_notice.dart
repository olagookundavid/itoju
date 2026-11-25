import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:itoju_mobile/core/Storage/storage_class.dart';
import 'package:itoju_mobile/core/auth/session.dart';
import 'package:itoju_mobile/core/colors/colors.dart';
import 'package:itoju_mobile/features/auth/pages/login.dart';
import 'package:itoju_mobile/features/widgets/utills.dart';
import 'package:itoju_mobile/sync/sync_controller.dart';
import 'package:itoju_mobile/sync/sync_schedule.dart';

/// Tells the person when their backup has quietly stopped working: they were
/// signed out because their session expired, or the last backup is well out of
/// date. Nothing at all when backups are fine, or when they have none.
class BackupNotice extends ConsumerStatefulWidget {
  const BackupNotice({super.key});

  @override
  ConsumerState<BackupNotice> createState() => _BackupNoticeState();
}

enum _Problem { expired, stale }

class _BackupNoticeState extends ConsumerState<BackupNotice> {
  _Problem? _problem;
  int _daysAgo = 0;
  bool _working = false;

  @override
  void initState() {
    super.initState();
    _decide();
  }

  Future<void> _decide() async {
    try {
      if (HiveStorage.get(HiveKeys.sessionExpired) == true) {
        if (mounted) setState(() => _problem = _Problem.expired);
        return;
      }
      if (!await Session.hasToken()) return;
      final sync = ref.read(syncControllerProvider);
      final last = sync.lastSyncAt;
      final now = DateTime.now();
      if (SyncSchedule.isBackupStale(now, last, sync.cadence) && mounted) {
        setState(() {
          _problem = _Problem.stale;
          _daysAgo = now.difference(last!).inDays;
        });
      }
    } catch (_) {
      // A notice is never worth an error: show nothing.
    }
  }

  Future<void> _backUpNow() async {
    setState(() => _working = true);
    final outcome = await ref.read(syncControllerProvider).backupNow();
    if (!mounted) return;
    setState(() => _working = false);
    if (outcome == SyncOutcome.synced) {
      setState(() => _problem = null);
    } else if (outcome == SyncOutcome.sessionExpired) {
      setState(() => _problem = _Problem.expired);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text("Couldn't back up just now. Check your connection and try again.")));
    }
  }

  @override
  Widget build(BuildContext context) {
    final problem = _problem;
    if (problem == null) return const SizedBox.shrink();
    final expired = problem == _Problem.expired;
    return Container(
      key: const Key('backupNotice'),
      width: double.infinity,
      margin: EdgeInsets.only(bottom: 16.h),
      padding: EdgeInsets.all(12.w),
      decoration: BoxDecoration(
        color: const Color(0xffFFF1F0),
        borderRadius: BorderRadius.circular(12.r),
      ),
      child: Row(children: [
        const Icon(Icons.cloud_off_outlined, color: Color(0xffB42318)),
        10.pw,
        Expanded(
          child: Text(
              expired
                  ? 'You were signed out, so your backup has paused. Your entries '
                      'are safe on this phone. Sign in again to keep backing them up.'
                  : 'Your last backup was ${_daysAgo == 1 ? '1 day' : '$_daysAgo days'} ago.',
              style: TextStyle(fontSize: 12.sp, color: AppColors.textGrey, height: 1.3)),
        ),
        TextButton(
          key: const Key('backupNoticeAction'),
          onPressed: _working
              ? null
              : expired
                  ? () => Navigator.of(context)
                      .push(MaterialPageRoute(builder: (_) => const SignInPage()))
                  : _backUpNow,
          child: Text(expired ? 'Sign in' : 'Back up now'),
        ),
      ]),
    );
  }
}
