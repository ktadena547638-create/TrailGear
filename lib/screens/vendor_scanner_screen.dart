import 'dart:convert';

import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../models/booking.dart';
import '../providers/booking_service_provider.dart';
import '../theme/app_colors.dart';
import '../utils/error_mapper.dart';
import '../widgets/admin_return_banner.dart';
import '../widgets/rental_handover_sheet.dart';

class VendorScannerScreen extends ConsumerStatefulWidget {
  const VendorScannerScreen({super.key});

  @override
  ConsumerState<VendorScannerScreen> createState() =>
      _VendorScannerScreenState();
}

class _VendorScannerScreenState extends ConsumerState<VendorScannerScreen> {
  Booking? _scannedBooking;
  bool _loadingBooking = false;
  String? _message;
  final _scanner = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
    formats: const [BarcodeFormat.qrCode],
  );

  String? _extractBookingId(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    if (trimmed.startsWith('{')) {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map<String, dynamic>) {
        final id = decoded['bookingId'];
        if (id is String && id.trim().isNotEmpty) {
          return id.trim();
        }
      }
      return null;
    }
    return trimmed;
  }

  Future<void> _onDetect(BarcodeCapture capture) async {
    if (_scannedBooking != null || _loadingBooking) return;
    final raw = capture.barcodes.firstOrNull?.rawValue;
    if (raw == null) return;

    String? bookingId;
    try {
      bookingId = _extractBookingId(raw);
      if (bookingId == null) {
        throw const FormatException('QR pass is missing a booking ID.');
      }
    } catch (error) {
      setState(() => _message = 'Invalid TrailGear pass: $error');
      return;
    }

    setState(() {
      _loadingBooking = true;
      _message = null;
    });
    _scanner.stop();

    try {
      final booking = await ref.read(bookingServiceProvider).getById(bookingId);
      if (!mounted) return;
      setState(() {
        _scannedBooking = booking;
        _loadingBooking = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadingBooking = false;
        _message = 'Could not load booking: ${ErrorMapper.message(error)}';
      });
      _scanner.start();
    }
  }

  void _resetScanner() {
    setState(() {
      _scannedBooking = null;
      _loadingBooking = false;
      _message = null;
    });
    _scanner.start();
  }

  @override
  void dispose() {
    _scanner.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Scan rental pass'),
      actions: [
        IconButton(
          tooltip: 'Vendor dashboard',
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
                  Text('Loading booking details…'),
                ],
              ),
            ),
          )
        else if (_scannedBooking == null)
          Expanded(
            child: MobileScanner(controller: _scanner, onDetect: _onDetect),
          )
        else
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Card(
                color: kPureWhite,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                  side: const BorderSide(color: kStoneBorder),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: RentalHandoverSheet(
                    booking: _scannedBooking!,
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
