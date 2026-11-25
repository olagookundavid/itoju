import 'package:flutter/material.dart';

/// Asks "Delete this [what]?" before a health record is removed, so a mis-tap on
/// the bin next to Save doesn't lose it. True only if the person confirms.
Future<bool> confirmDelete(BuildContext context, String what) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text('Delete this $what?'),
      content: const Text('This cannot be undone.'),
      actions: [
        TextButton(
          key: const Key('cancelDelete'),
          onPressed: () => Navigator.pop(dialogContext, false),
          child: const Text('Cancel'),
        ),
        TextButton(
          key: const Key('confirmDelete'),
          style: TextButton.styleFrom(foregroundColor: Colors.red.shade600),
          onPressed: () => Navigator.pop(dialogContext, true),
          child: const Text('Delete'),
        ),
      ],
    ),
  );
  return confirmed == true; // dismissing the dialog counts as "no"
}
