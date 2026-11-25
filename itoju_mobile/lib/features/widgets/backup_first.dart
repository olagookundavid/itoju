import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:itoju_mobile/core/auth/session.dart';
import 'package:itoju_mobile/sync/sync_controller.dart';
import 'package:itoju_mobile/sync/sync_engine.dart';

/// Before something erases the data on this phone: if the person is signed in and
/// has entries that are not backed up yet, offer to back them up first.
///
/// True means carry on with the erase (nothing to lose, or the person chose to);
/// false means stop.
Future<bool> offerBackupFirst(BuildContext context, WidgetRef ref) async {
  if (!await Session.hasToken()) return true; // no account to back up to
  if (!await ref.read(syncEngineProvider).hasPending()) return true;
  if (!context.mounted) return false;

  final choice = await showDialog<String>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Some entries are not backed up'),
      content: const Text(
        'Entries you logged recently have not been backed up yet. If you erase '
        'this phone now they are lost for good. Back them up first?',
      ),
      actions: [
        TextButton(
          key: const Key('backupFirstCancel'),
          onPressed: () => Navigator.pop(dialogContext, 'cancel'),
          child: const Text('Cancel'),
        ),
        TextButton(
          key: const Key('backupFirstSkip'),
          onPressed: () => Navigator.pop(dialogContext, 'skip'),
          child: const Text('Erase without backing up',
              style: TextStyle(color: Colors.red)),
        ),
        TextButton(
          key: const Key('backupFirstBackup'),
          onPressed: () => Navigator.pop(dialogContext, 'backup'),
          child: const Text('Back up first'),
        ),
      ],
    ),
  );
  if (choice == 'skip') return true;
  if (choice != 'backup') return false;

  final outcome = await ref.read(syncControllerProvider).backupNow();
  if (outcome == SyncOutcome.synced) return true;
  if (!context.mounted) return false;
  final anyway = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text("Couldn't back up"),
      content: Text(
        "${_why(outcome)} Your recent entries are still only on this phone.",
      ),
      actions: [
        TextButton(
          key: const Key('backupFailedCancel'),
          onPressed: () => Navigator.pop(dialogContext, false),
          child: const Text('Cancel'),
        ),
        TextButton(
          key: const Key('backupFailedErase'),
          onPressed: () => Navigator.pop(dialogContext, true),
          child: const Text('Erase anyway', style: TextStyle(color: Colors.red)),
        ),
      ],
    ),
  );
  return anyway == true;
}

String _why(SyncOutcome outcome) => switch (outcome) {
      SyncOutcome.sessionExpired => 'You were signed out. Sign in again first.',
      SyncOutcome.serverError => 'The server had a problem.',
      SyncOutcome.accountSwitchPending =>
        'A different account is signed in on this phone.',
      SyncOutcome.busy => 'A backup is already running.',
      _ => 'The phone could not reach the server.',
    };
