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
    child: ActionChip(
      label: Text(label, style: const TextStyle(fontSize: 11)),
      onPressed: onTap,
      backgroundColor: selected ? kPineGreen : kChalkWhite,
      labelStyle: TextStyle(color: selected ? kPureWhite : kSlateMoss),
      side: BorderSide(color: selected ? kPineGreen : kStoneBorder),
    ),
  );
}
