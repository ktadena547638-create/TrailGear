import 'package:flutter/material.dart'; // ignore: deprecated_member_use

import '../models/booking.dart';
import '../theme/app_colors.dart';

class StatusBadge extends StatelessWidget {
  const StatusBadge({required this.status, super.key});

  final BookingStatus status;

  @override
  Widget build(BuildContext context) {
    final (background, foreground, label) = switch (status) {
      BookingStatus.paid => (
        const Color(0xFFE8F5E9),
        kSuccessGreen,
        'PAID • READY FOR PICKUP',
      ),
      BookingStatus.active => (
        const Color(0xFFFFF3E0),
        kSafetyOrange,
        'ACTIVE SESSION',
      ),
      BookingStatus.returned => (kLightGreen, kSlateMoss, 'RETURNED'),
      BookingStatus.cancelled => (kLightGreen, kSlateMoss, 'CANCELLED'),
      BookingStatus.pending => (
        const Color(0xFFFFF3E0),
        kSafetyOrange,
        'PAYMENT PENDING',
      ),
      BookingStatus.expired => (kLightGreen, kSlateMoss, 'EXPIRED'),
      BookingStatus.paymentFailed => (
        const Color(0xFFFFEBEE),
        kAlertRed,
        'PAYMENT FAILED',
      ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: foreground.withValues(alpha: 0.4)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: foreground,
          fontSize: 10,
          fontWeight: FontWeight.bold,
          letterSpacing: 0.8,
        ),
      ),
    );
  }
}
