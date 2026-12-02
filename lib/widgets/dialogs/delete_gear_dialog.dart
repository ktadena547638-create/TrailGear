import 'package:flutter/material.dart'; // ignore: deprecated_member_use

class DeleteGearDialog extends StatelessWidget {
  const DeleteGearDialog({required this.gearName, super.key});

  final String gearName;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Retire gear?'),
    content: Text(
      'Mark $gearName as retired and unavailable? Past bookings and receipts will be kept.',
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context, false),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, true),
        child: const Text('Retire gear'),
      ),
    ],
  );
}
