// Scans renter QR passes to look up bookings and confirm gear handover or return.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../models/booking.dart';
import '../providers/booking_service_provider.dart';
import '../theme/app_colors.dart';
import '../utils/currency.dart';
import '../utils/date_format.dart';
import '../utils/error_mapper.dart';
import '../widgets/admin_return_banner.dart';
import '../widgets/rental_handover_sheet.dart';
import '../widgets/status_badge.dart';

// Camera QR scanner screen that loads single or grouped bookings into a handover view.
class VendorScannerScreen extends ConsumerStatefulWidget {
  const VendorScannerScreen({super.key});

  @override
  ConsumerState<VendorScannerScreen> createState() =>
      _VendorScannerScreenState();
}

class _VendorScannerScreenState extends ConsumerState<VendorScannerScreen>
    with WidgetsBindingObserver {
  Booking? _scannedBooking;
  List<Booking> _scannedGroup = const [];
  bool _loadingBooking = false;
  bool _isHandlingScan = false;
  bool _groupBusy = false;
  String? _message;

  final _manualIdController = TextEditingController();
  final _scanner = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
    formats: const [BarcodeFormat.qrCode],
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scannedBooking == null && _scannedGroup.isEmpty) {
        unawaited(_startCameraSafely());
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) return;
    if (state == AppLifecycleState.resumed &&
        _scannedBooking == null &&
        _scannedGroup.isEmpty &&
        !_loadingBooking) {
      unawaited(_startCameraSafely());
    } else if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      unawaited(_stopCameraSafely());
    }
  }

  Future<void> _startCameraSafely() async {
    try {
      await _scanner.start();
    } catch (_) {
      // Camera permission or hardware errors are surfaced by MobileScanner.errorBuilder.
    }
  }

  Future<void> _stopCameraSafely() async {
    try {
      await _scanner.stop();
    } catch (_) {}
  }

  // Parses either a checkoutGroupId or a single bookingId from the QR payload.
  ({String? bookingId, String? groupId}) _parseQrPayload(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return (bookingId: null, groupId: null);
    if (trimmed.startsWith('{')) {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map<String, dynamic>) {
        final groupId = decoded['checkoutGroupId'];
        if (groupId is String && groupId.trim().isNotEmpty) {
          return (bookingId: null, groupId: groupId.trim());
        }
        final id = decoded['bookingId'];
        if (id is String && id.trim().isNotEmpty) {
          return (bookingId: id.trim(), groupId: null);
        }
      }
      return (bookingId: null, groupId: null);
    }
    return (bookingId: trimmed, groupId: null);
  }

  // Handles live QR camera detections without duplicate triggers.
  Future<void> _onDetect(BarcodeCapture capture) async {
    if (_isHandlingScan ||
        _scannedBooking != null ||
        _scannedGroup.isNotEmpty ||
        _loadingBooking) {
      return;
    }
    final raw = capture.barcodes.firstOrNull?.rawValue;
    if (raw == null || raw.trim().isEmpty) return;
    await _lookupPayload(raw);
  }

  // Looks up a booking or group pass from either QR payload or manual ID input.
  Future<void> _lookupPayload(String raw) async {
    if (_isHandlingScan || _loadingBooking) return;

    ({String? bookingId, String? groupId}) parsed;
    try {
      parsed = _parseQrPayload(raw);
      if (parsed.bookingId == null && parsed.groupId == null) {
        throw const FormatException('Enter or scan a valid booking or group ID.');
      }
    } catch (error) {
      setState(() => _message = 'Invalid TrailGear pass: $error');
      return;
    }

    setState(() {
      _isHandlingScan = true;
      _loadingBooking = true;
      _message = null;
    });
    await _stopCameraSafely();

    try {
      final service = ref.read(bookingServiceProvider);
      if (parsed.groupId != null) {
        var group = await service.getBookingsByGroup(parsed.groupId!);
        if (group.isNotEmpty) {
          if (group.every((b) => b.status == BookingStatus.cancelled)) {
            if (!mounted) return;
            setState(() {
              _message = 'This booking was cancelled by the renter.';
              _loadingBooking = false;
              _isHandlingScan = false;
            });
            await _startCameraSafely();
            return;
          }
          final pendingIds = group
              .where((b) => b.status == BookingStatus.pending)
              .map((b) => b.id)
              .toList();
          if (pendingIds.isNotEmpty) {
            await service.verifyPaymentOnQrScan(pendingIds);
            group = await service.getBookingsByGroup(parsed.groupId!);
          }
          if (!mounted) return;
          setState(() {
            if (group.length == 1) {
              _scannedBooking = group.first;
            } else {
              _scannedGroup = group;
            }
            _loadingBooking = false;
            _isHandlingScan = false;
          });
          return;
        }
      }

      final lookupId = parsed.bookingId ?? parsed.groupId!;
      // Try single booking first, then fall back to group ID lookup for manual entry.
      try {
        var booking = await service.getById(lookupId);
        if (booking.status == BookingStatus.cancelled) {
          if (!mounted) return;
          setState(() {
            _message = 'This booking was cancelled by the renter.';
            _loadingBooking = false;
            _isHandlingScan = false;
          });
          await _startCameraSafely();
          return;
        }
        if (booking.status == BookingStatus.pending) {
          await service.verifyPaymentOnQrScan([booking.id]);
          booking = await service.getById(lookupId);
        }
        if (!mounted) return;
        setState(() {
          _scannedBooking = booking;
          _loadingBooking = false;
          _isHandlingScan = false;
        });
        return;
      } catch (_) {
        var group = await service.getBookingsByGroup(lookupId);
        if (group.isEmpty) rethrow;
        if (group.every((b) => b.status == BookingStatus.cancelled)) {
          if (!mounted) return;
          setState(() {
            _message = 'This booking was cancelled by the renter.';
            _loadingBooking = false;
            _isHandlingScan = false;
          });
          await _startCameraSafely();
          return;
        }
        final pendingIds = group
            .where((b) => b.status == BookingStatus.pending)
            .map((b) => b.id)
            .toList();
        if (pendingIds.isNotEmpty) {
          await service.verifyPaymentOnQrScan(pendingIds);
          group = await service.getBookingsByGroup(lookupId);
        }
        if (!mounted) return;
        setState(() {
          if (group.length == 1) {
            _scannedBooking = group.first;
          } else {
            _scannedGroup = group;
          }
          _loadingBooking = false;
          _isHandlingScan = false;
        });
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadingBooking = false;
        _isHandlingScan = false;
        _message = 'Could not load booking: ${ErrorMapper.message(error)}';
      });
      await _startCameraSafely();
    }
  }

  Future<void> _confirmGroupPickup(List<Booking> paidItems) async {
    if (_groupBusy || paidItems.isEmpty) return;
    setState(() => _groupBusy = true);
    try {
      final service = ref.read(bookingServiceProvider);
      await service.confirmPickupBatch(
        paidItems.map((b) => b.id).toList(),
        qrVerified: true,
      );
      final groupId = paidItems.first.checkoutGroupId ?? paidItems.first.id;
      final refreshed = await service.getBookingsByGroup(groupId);
      if (!mounted) return;
      setState(() => _scannedGroup = refreshed);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Confirmed pickup for ${paidItems.length} items.'),
          backgroundColor: kSuccessGreen,
        ),
      );
    } catch (error) {
      if (mounted) {
        setState(() => _message = ErrorMapper.message(error));
      }
    } finally {
      if (mounted) setState(() => _groupBusy = false);
    }
  }

  Future<void> _confirmGroupReturn(List<Booking> activeItems) async {
    if (_groupBusy || activeItems.isEmpty) return;
    setState(() => _groupBusy = true);
    try {
      final service = ref.read(bookingServiceProvider);
      await service.returnRentalGroup(activeItems.map((b) => b.id).toList());
      final groupId = activeItems.first.checkoutGroupId ?? activeItems.first.id;
      final refreshed = await service.getBookingsByGroup(groupId);
      if (!mounted) return;
      setState(() => _scannedGroup = refreshed);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Confirmed return for ${activeItems.length} items.'),
          backgroundColor: kSuccessGreen,
        ),
      );
    } catch (error) {
      if (mounted) {
        setState(() => _message = ErrorMapper.message(error));
      }
    } finally {
      if (mounted) setState(() => _groupBusy = false);
    }
  }

  // Clears the current handover sheet and restarts the live camera scanner.
  Future<void> _resetScanner() async {
    setState(() {
      _scannedBooking = null;
      _scannedGroup = const [];
      _loadingBooking = false;
      _isHandlingScan = false;
      _message = null;
    });
    await _startCameraSafely();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _manualIdController.dispose();
    _scanner.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Scan rental pass'),
        actions: [
          IconButton(
            tooltip: 'Operations',
            onPressed: () => context.go('/vendor'),
            icon: const Icon(Icons.home_outlined),
          ),
        ],
      ),
      body: Column(
        children: [
          const AdminReturnBanner(),
          if (_loadingBooking)
            const Expanded(
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(),
                    SizedBox(height: 12),
                    Text('Loading booking details...'),
                  ],
                ),
              ),
            )
          else if (_scannedGroup.isNotEmpty)
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: _buildGroupHandoverCard(),
              ),
            )
          else if (_scannedBooking == null)
            Expanded(
              child: Column(
                children: [
                  Expanded(
                    child: ClipRect(
                      child: MobileScanner(
                        controller: _scanner,
                        onDetect: _onDetect,
                        errorBuilder: (context, error) => Container(
                          color: kTrailCharcoal,
                          alignment: Alignment.center,
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.videocam_off_outlined,
                                color: kPureWhite,
                                size: 44,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                'Camera unavailable (${error.errorCode.name}). Use manual ID lookup below.',
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: kPureWhite),
                              ),
                              const SizedBox(height: 12),
                              SizedBox(
                                height: 44,
                                child: OutlinedButton(
                                  onPressed: _startCameraSafely,
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: kPureWhite,
                                    side: const BorderSide(color: kPureWhite),
                                  ),
                                  child: const Text('Retry camera'),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                    decoration: const BoxDecoration(
                      color: kPureWhite,
                      border: Border(top: BorderSide(color: kStoneBorder)),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _manualIdController,
                            textInputAction: TextInputAction.search,
                            onSubmitted: (value) => _lookupPayload(value),
                            decoration: const InputDecoration(
                              hintText: 'Enter Booking or Group ID',
                              isDense: true,
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 12,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          height: 44,
                          child: FilledButton(
                            onPressed: () =>
                                _lookupPayload(_manualIdController.text),
                            child: const Text('Look up'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            )
          else
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Card(
                  color: kPureWhite,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: const BorderSide(color: kStoneBorder),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: RentalHandoverSheet(
                      booking: _scannedBooking!,
                      fromQrScan: true,
                      onScanAnother: _resetScanner,
                    ),
                  ),
                ),
              ),
            ),
          if (_message != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Text(
                _message!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: kAlertRed),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildGroupHandoverCard() {
    final paidItems = _scannedGroup.where(isForPickupBooking).toList();
    final activeItems = _scannedGroup.where(isInUseBooking).toList();
    final first = _scannedGroup.first;
    final total = _scannedGroup.fold<double>(0, (s, b) => s + b.totalAmount);

    return Card(
      color: kPureWhite,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: kStoneBorder),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Group Pass (${_scannedGroup.length} items)',
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: kTrailCharcoal,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${first.renterName} · ${first.hubName} · ${formatPhp(total)}',
              style: const TextStyle(color: kSlateMoss, fontSize: 13),
            ),
            const Divider(height: 22),
            for (final item in _scannedGroup)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  item.gearName,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  '${item.rentalUnits} ${item.billingUnit == 'daily' ? 'day(s)' : 'hour(s)'} · ${formatReadableDateRange(item.startAt, item.endAt)}',
                  style: const TextStyle(fontSize: 12),
                ),
                trailing: StatusBadge(status: item.status),
                onTap: () => showRentalHandoverSheet(context, item),
              ),
            const SizedBox(height: 12),
            if (paidItems.isNotEmpty)
              SizedBox(
                height: 44,
                child: FilledButton(
                  onPressed: _groupBusy
                      ? null
                      : () => _confirmGroupPickup(paidItems),
                  child: Text('Confirm Pickup All (${paidItems.length})'),
                ),
              ),
            if (activeItems.isNotEmpty) ...[
              const SizedBox(height: 8),
              SizedBox(
                height: 44,
                child: FilledButton(
                  onPressed: _groupBusy
                      ? null
                      : () => _confirmGroupReturn(activeItems),
                  child: Text('Confirm Return All (${activeItems.length})'),
                ),
              ),
            ],
            const SizedBox(height: 8),
            SizedBox(
              height: 44,
              child: OutlinedButton(
                onPressed: _resetScanner,
                child: const Text('Scan another pass'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
