import 'package:flutter/material.dart';

/// Asks the admin to confirm before a KasiPool order is closed. Closing cannot
/// be undone and opens the next order, so it needs an explicit "Yes, close
/// order". Returns true only on that button; Cancel, tapping outside or going
/// back all return false.
Future<bool> confirmCloseOrder(
  BuildContext context, {
  required int orderId,
}) async {
  final sure = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Close this order?'),
      content: Text(
        'Order #$orderId will be closed. Members can no longer add to it, and '
        'a new order will open for this KasiPool. This cannot be undone.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: Colors.red),
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('Yes, close order'),
        ),
      ],
    ),
  );
  return sure ?? false;
}
