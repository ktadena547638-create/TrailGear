// Segmented toggle for choosing hourly or daily rental pricing.
import 'package:flutter/material.dart'; // ignore: deprecated_member_use

// Lets renters pick between hourly and daily billing units during checkout.
class BillingUnitSelector extends StatelessWidget {
  const BillingUnitSelector({
    required this.selected,
    required this.onChanged,
    super.key,
  });

  final String? selected;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Rental billing unit',
    child: SegmentedButton<String>(
      segments: const [
        ButtonSegment(value: 'hourly', label: Text('Hourly')),
        ButtonSegment(value: 'daily', label: Text('Daily')),
      ],
      selected: selected == null ? {} : {selected!},
      emptySelectionAllowed: true,
      onSelectionChanged: (selection) => onChanged(selection.first),
    ),
  );
}
