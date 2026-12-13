// Top banner on the renter dashboard linking to the active or paid QR pass.
import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:go_router/go_router.dart';

import '../models/booking.dart';
import '../theme/app_colors.dart';
import 'rental_countdown.dart';
import 'status_badge.dart';

// Displays a tappable bar that opens the renter's current QR pass screen.
class ActivePassBanner extends StatelessWidget {
  const ActivePassBanner({required this.booking, super.key});

  final Booking booking;

  @override
  Widget build(BuildContext context) => Material(
    color: kLightGreen,
    child: InkWell(
      onTap: () => context.push('/pass', extra: booking),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            const Icon(Icons.qr_code_2, color: kPineGreen),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    booking.gearName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 4),
                  StatusBadge(status: booking.status),
                  if (booking.status == BookingStatus.active)
                    OverdueTimerBadge(booking: booking, compact: true),
                ],
              ),
            ),
            const Text('Open pass', style: TextStyle(color: kPineGreen)),
            const Icon(Icons.chevron_right, color: kPineGreen),
          ],
        ),
      ),
    ),
  );
}
