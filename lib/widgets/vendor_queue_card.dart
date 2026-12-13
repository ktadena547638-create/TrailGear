// Booking card in the vendor queue with quick Confirm Pickup or Mark Returned actions.
import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/booking.dart';
import '../providers/user_profile_provider.dart';
import '../theme/app_colors.dart';
import '../utils/currency.dart';
import '../utils/date_format.dart';
import 'profile_avatar.dart';
import 'rental_handover_sheet.dart';
import 'status_badge.dart';

// Displays renter info, gear summary, and opens the handover sheet on tap.
class VendorQueueCard extends ConsumerWidget {
  const VendorQueueCard({required this.booking, super.key});

  final Booking booking;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isPaid = booking.status == BookingStatus.paid;
    final isActive = booking.status == BookingStatus.active;
    final isAdmin =
        ref.watch(userProfileProvider).asData?.value['role'] == 'admin';
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      color: kPureWhite,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: kStoneBorder),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => showRentalHandoverSheet(context, booking),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            children: [
              Row(
                children: [
                  ProfileAvatar(
                    name: booking.renterName,
                    photoUrl: booking.renterPhotoUrl,
                    radius: 22,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          booking.renterName,
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        Text(
                          '${booking.gearName} · ${booking.rentalUnits} ${booking.billingUnit == 'daily' ? 'day(s)' : 'hour(s)'}',
                          style: const TextStyle(color: kSlateMoss, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  StatusBadge(status: booking.status),
                ],
              ),
              const Divider(height: 22),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${formatPhp(booking.agreedRate)}/${booking.billingUnit == 'daily' ? 'day' : 'hour'} · ${formatPhp(booking.totalAmount)} · ${booking.hubName}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  if (isPaid && isAdmin)
                    FilledButton(
                      onPressed: () =>
                          showRentalHandoverSheet(context, booking),
                      style: FilledButton.styleFrom(
                        backgroundColor: kPineGreen,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: const Text(
                        'Approve Without QR',
                        style: TextStyle(fontSize: 12),
                      ),
                    )
                  else if (isPaid)
                    const Text(
                      'Scan QR at counter',
                      style: TextStyle(
                        color: kSlateMoss,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    )
                  else if (isActive)
                    FilledButton(
                      onPressed: () =>
                          showRentalHandoverSheet(context, booking),
                      style: FilledButton.styleFrom(
                        backgroundColor: kPineGreen,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: const Text(
                        'Confirm Return',
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  formatReadableDateRange(booking.startAt, booking.endAt),
                  style: const TextStyle(color: kSlateMoss, fontSize: 11),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
