// Confirmation dialog and flow for renter-initiated pre-pickup booking cancellation.
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../models/booking.dart';
import '../providers/booking_service_provider.dart';
import '../providers/notification_service_provider.dart';
import '../services/notification_service.dart';
import '../theme/app_colors.dart';
import '../utils/error_mapper.dart';

const _quickReasons = [
  'Change of plans',
  'Wrong schedule',
  'Found alternative',
  'Other',
];

/// Prompts the renter to confirm cancellation (with optional reason and group item selection),
/// executes the atomic Firestore cancellation, and triggers an immediate local heads-up alert.
Future<bool> showCancelBookingFlow(
  BuildContext context,
  WidgetRef ref, {
  required List<Booking> bookings,
}) async {
  final cancellable = bookings.where(isCancellableBooking).toList();
  if (cancellable.isEmpty) return false;

  final choice = await showDialog<_CancelDialogResult>(
    context: context,
    builder: (_) => _CancelBookingDialog(bookings: cancellable),
  );
  if (choice == null || choice.selectedIds.isEmpty || !context.mounted) {
    return false;
  }

  try {
    final result = await ref
        .read(bookingServiceProvider)
        .cancelBookingByRenter(
          bookingIds: choice.selectedIds,
          reason: choice.reason,
        );

    final notificationService = ref.read(notificationServiceProvider);
    for (final id in choice.selectedIds) {
      await notificationService.cancelRentalAlerts(id);
    }

    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    if (uid.isNotEmpty) {
      NotificationService.markPopupShown(uid, result.renterNotificationId);
    }
    await notificationService.showInstantNotification(
      id: result.renterNotificationId,
      title: result.renterNotificationTitle,
      body: result.renterNotificationBody,
    );

    if (context.mounted) {
      final messenger = ScaffoldMessenger.of(context);
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            result.hadPaidItems
                ? 'Cancelled — contact hub staff regarding payment.'
                : 'Booking cancelled: ${result.itemSummary}. Slot released.',
          ),
        ),
      );
    }
    return true;
  } catch (error) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(ErrorMapper.message(error)),
          backgroundColor: kAlertRed,
        ),
      );
    }
    return false;
  }
}

class _CancelDialogResult {
  const _CancelDialogResult({required this.selectedIds, this.reason});

  final List<String> selectedIds;
  final String? reason;
}

class _CancelBookingDialog extends StatefulWidget {
  const _CancelBookingDialog({required this.bookings});

  final List<Booking> bookings;

  @override
  State<_CancelBookingDialog> createState() => _CancelBookingDialogState();
}

class _CancelBookingDialogState extends State<_CancelBookingDialog> {
  late final Set<String> _selectedIds;
  String? _selectedReason;
  final _noteController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _selectedIds = widget.bookings.map((b) => b.id).toSet();
  }

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isGroup = widget.bookings.length > 1;
    final selectedBookings = widget.bookings
        .where((b) => _selectedIds.contains(b.id))
        .toList();
    final hasPaid = selectedBookings.any((b) => b.status == BookingStatus.paid);
    final first = widget.bookings.first;
    final pickupLabel = DateFormat(
      'MMM d, yyyy · h:mm a',
    ).format(first.startAt);

    return AlertDialog(
      title: Text(
        isGroup ? 'Cancel Reservation Group' : 'Cancel Booking',
        style: const TextStyle(fontWeight: FontWeight.bold),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!isGroup) ...[
              Text(
                first.gearName.trim().isEmpty ? 'Gear' : first.gearName,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 15,
                  color: kTrailCharcoal,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '${first.hubName} · Pickup $pickupLabel',
                style: const TextStyle(fontSize: 12.5, color: kSlateMoss),
              ),
            ] else ...[
              Text(
                'Select the items to cancel from ${first.hubName} (Pickup $pickupLabel):',
                style: const TextStyle(fontSize: 12.5, color: kSlateMoss),
              ),
              const SizedBox(height: 8),
              ...widget.bookings.map((item) {
                final checked = _selectedIds.contains(item.id);
                return CheckboxListTile(
                  value: checked,
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(
                    item.gearName.trim().isEmpty ? 'Gear' : item.gearName,
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(
                    DateFormat('MMM d · h:mm a').format(item.startAt),
                    style: const TextStyle(fontSize: 12, color: kSlateMoss),
                  ),
                  onChanged: (value) {
                    setState(() {
                      if (value == true) {
                        _selectedIds.add(item.id);
                      } else {
                        _selectedIds.remove(item.id);
                      }
                    });
                  },
                );
              }),
            ],
            if (hasPaid) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF3C7),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: kWarningAmber.withValues(alpha: 0.45),
                  ),
                ),
                child: const Text(
                  'Payment status will be marked for staff review. Please contact hub staff regarding payment.',
                  style: TextStyle(fontSize: 12, color: kTrailCharcoal),
                ),
              ),
            ],
            const SizedBox(height: 14),
            const Text(
              'Reason (optional)',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: kTrailCharcoal,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: _quickReasons.map((reason) {
                final selected = _selectedReason == reason;
                return ChoiceChip(
                  label: Text(reason, style: const TextStyle(fontSize: 12)),
                  selected: selected,
                  showCheckmark: false,
                  selectedColor: kPineGreen,
                  labelStyle: TextStyle(
                    color: selected ? kPureWhite : kTrailCharcoal,
                  ),
                  onSelected: (_) {
                    setState(() {
                      _selectedReason = selected ? null : reason;
                    });
                  },
                );
              }).toList(),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _noteController,
              maxLength: 200,
              maxLines: 2,
              decoration: const InputDecoration(
                hintText: 'Add an optional note...',
                isDense: true,
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Keep Booking'),
        ),
        FilledButton(
          onPressed: _selectedIds.isEmpty
              ? null
              : () {
                  final custom = _noteController.text.trim();
                  final reason = switch ((_selectedReason, custom.isNotEmpty)) {
                    (final r?, true) when r != 'Other' => '$r — $custom',
                    (_, true) => custom,
                    (final r?, false) => r,
                    _ => null,
                  };
                  Navigator.pop(
                    context,
                    _CancelDialogResult(
                      selectedIds: _selectedIds.toList(),
                      reason: reason,
                    ),
                  );
                },
          style: FilledButton.styleFrom(backgroundColor: kAlertRed),
          child: Text(
            isGroup && _selectedIds.length == widget.bookings.length
                ? 'Cancel All (${_selectedIds.length})'
                : 'Confirm Cancellation',
          ),
        ),
      ],
    );
  }
}
