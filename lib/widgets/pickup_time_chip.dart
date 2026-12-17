// Selectable hour chip used on booking and cart screens to pick a rental start time.
import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:intl/intl.dart';

import '../theme/app_colors.dart';

// Renders an hourly pickup time button that disables itself when stock is full.
class PickupTimeChip extends StatelessWidget {
  const PickupTimeChip({
    required this.hour,
    required this.selected,
    required this.available,
    required this.onSelected,
    super.key,
  });

  final int hour;
  final bool selected;
  final bool available;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final label = DateFormat('h:mm a').format(DateTime(2026, 1, 1, hour));
    return Semantics(
      label: 'Pickup time $label',
      selected: selected,
      button: true,
      child: ChoiceChip(
        label: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label),
            if (selected) ...[
              const SizedBox(width: 5),
              const Icon(Icons.check_circle, size: 16),
            ],
          ],
        ),
        selected: selected,
        onSelected: available ? (_) => onSelected(hour) : null,
        selectedColor: kPineGreen,
        showCheckmark: false,
        checkmarkColor: kPureWhite,
        side: BorderSide(
          color: selected ? kPineGreen : kStoneBorder,
          width: selected ? 2 : 1,
        ),
        labelStyle: TextStyle(
          color: selected ? kPureWhite : kTrailCharcoal,
          fontWeight: selected ? FontWeight.bold : FontWeight.normal,
        ),
      ),
    );
  }
}
