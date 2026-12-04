import 'package:flutter/material.dart'; // ignore: deprecated_member_use

import '../theme/app_colors.dart';

class HubChip extends StatelessWidget {
  const HubChip({
    required this.label,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 8),
    child: SizedBox(
      height: 36,
      child: ChoiceChip(
        label: Text(label),
        selected: selected,
        onSelected: (_) => onTap(),
        selectedColor: kPineGreen,
        backgroundColor: kPureWhite,
        showCheckmark: false,
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.compact,
        side: BorderSide(color: selected ? kPineGreen : kStoneBorder),
        labelStyle: TextStyle(
          color: selected ? kPureWhite : kTrailCharcoal,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
  );
}
