import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/booking.dart';
import '../providers/booking_service_provider.dart';
import '../theme/app_colors.dart';
import '../utils/currency.dart';
import '../utils/error_mapper.dart';
import 'profile_avatar.dart';
import 'status_badge.dart';

class VendorQueueCard extends ConsumerWidget {
  const VendorQueueCard({required this.booking, super.key});

  final Booking booking;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      color: kPureWhite,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: kStoneBorder),
      ),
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
                if (booking.status == BookingStatus.active)
                  TextButton(
                    onPressed: () async {
                      try {
                        final result = await ref
                            .read(bookingServiceProvider)
                            .returnRental(booking.id);
                        if (context.mounted) {
                          final fee = result['lateFeeAmount'] as num? ?? 0;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                fee > 0
                                    ? 'Gear returned. Late fee ${formatPhp(fee)}: ${result['lateFeeStatus']}.'
                                    : 'Gear return recorded.',
                              ),
                            ),
                          );
                        }
                      } catch (error) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                'Return failed: ${ErrorMapper.message(error)}',
                              ),
                            ),
                          );
                        }
                      }
                    },
                    child: const Text('Process return'),
                  ),
              ],
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                '${booking.startAt.toLocal()} – ${booking.endAt.toLocal()}',
                style: const TextStyle(color: kSlateMoss, fontSize: 11),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
