import 'dart:convert';

import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../providers/booking_service_provider.dart';
import '../theme/app_colors.dart';
import '../utils/error_mapper.dart';
import '../widgets/admin_return_banner.dart';

class VendorScannerScreen extends ConsumerStatefulWidget {
  const VendorScannerScreen({super.key});

  @override
  ConsumerState<VendorScannerScreen> createState() =>
      _VendorScannerScreenState();
}

class _VendorScannerScreenState extends ConsumerState<VendorScannerScreen> {
  Map<String, dynamic>? _payload;
  bool _physicalIdVerified = false;
  bool _processing = false;
  String? _message;
  final _scanner = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
    formats: const [BarcodeFormat.qrCode],
  );

  void _onDetect(BarcodeCapture capture) {
    if (_payload != null) return;
    final raw = capture.barcodes.firstOrNull?.rawValue;
    if (raw == null) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic> ||
          decoded['bookingId'] is! String ||
          decoded['renterUid'] is! String ||
          decoded['gearId'] is! String ||
          decoded['duration'] is! num ||
          decoded['serverTimestamp'] is! String) {
        throw const FormatException('QR pass data is incomplete.');
      }
      setState(() {
        _payload = decoded;
        _message = null;
      });
      _scanner.stop();
    } catch (error) {
      setState(() => _message = 'Invalid TrailGear pass: $error');
    }
  }

  Future<void> _confirmHandover() async {
    final payload = _payload;
    if (payload == null || !_physicalIdVerified || _processing) return;
    setState(() => _processing = true);
    try {
      await ref
          .read(bookingServiceProvider)
          .verifyHandover(
            bookingId: payload['bookingId'] as String,
            renterUid: payload['renterUid'] as String,
            gearId: payload['gearId'] as String,
            duration: (payload['duration'] as num).toInt(),
            serverTimestamp: payload['serverTimestamp'] as String,
            billingUnit: payload['billingUnit'] as String?,
            rentalUnits: (payload['rentalUnits'] as num?)?.toInt(),
            agreedRate: (payload['agreedRate'] as num?)?.toDouble(),
            totalAmount: (payload['totalAmount'] as num?)?.toDouble(),
            startAt: payload['startAt'] as String?,
            endAt: payload['endAt'] as String?,
          );
      if (mounted) {
        setState(() => _message = 'Handover verified. Rental is now active.');
      }
    } catch (error) {
      if (mounted) {
        setState(
          () =>
              _message = 'Could not verify pass: ${ErrorMapper.message(error)}',
        );
      }
    } finally {
      if (mounted) setState(() => _processing = false);
    }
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
        if (_payload == null)
          Expanded(
            child: MobileScanner(controller: _scanner, onDetect: _onDetect),
          )
        else
          Expanded(
            child: Center(
              child: Card(
                margin: const EdgeInsets.all(20),
                color: kPureWhite,
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Icon(Icons.qr_code_2, size: 44, color: kPineGreen),
                      const SizedBox(height: 12),
                      Text('Booking ${_payload!['bookingId']}'),
                      Text('Gear ${_payload!['gearId']}'),
                      Text('Renter ${_payload!['renterUid']}'),
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        value: _physicalIdVerified,
                        onChanged: _processing
                            ? null
                            : (value) => setState(
                                () => _physicalIdVerified = value ?? false,
                              ),
                        title: const Text(
                          'I checked the renter’s physical ID.',
                        ),
                      ),
                      ElevatedButton(
                        onPressed: _processing || !_physicalIdVerified
                            ? null
                            : _confirmHandover,
                        child: Text(
                          _processing
                              ? 'Verifying…'
                              : 'Verify handover and activate',
                        ),
                      ),
                      TextButton(
                        onPressed: _processing
                            ? null
                            : () {
                                setState(() {
                                  _payload = null;
                                  _physicalIdVerified = false;
                                  _message = null;
                                });
                                _scanner.start();
                              },
                        child: const Text('Scan another pass'),
                      ),
                    ],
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
              style: TextStyle(
                color: _message!.startsWith('Handover')
                    ? kSuccessGreen
                    : kAlertRed,
              ),
            ),
          ),
      ],
    ),
  );
}
