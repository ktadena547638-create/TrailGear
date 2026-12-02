import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_stripe/flutter_stripe.dart';

import '../config/env.dart';
import '../utils/currency.dart';
import 'booking_service.dart';

enum PaymentResult { succeeded, failed }

class PaymentService {
  PaymentService({BookingService? bookings})
    : _bookings = bookings ?? BookingService();

  final BookingService _bookings;

  Future<PaymentResult> payForBooking(
    BuildContext context,
    String bookingId, {
    required double amount,
  }) async {
    if (Env.useSimulatedPayments) {
      final succeeds = await _chooseLocalResult(context, amount);
      await _bookings.simulateEmulatorPayment(bookingId, succeeds: succeeds);
      return succeeds ? PaymentResult.succeeded : PaymentResult.failed;
    }

    if (Env.stripePublishableKey.isEmpty) {
      throw StateError(
        'Set STRIPE_PUBLISHABLE_KEY with --dart-define before taking payments.',
      );
    }
    Stripe.publishableKey = Env.stripePublishableKey;
    await Stripe.instance.applySettings();
    final intent = await _bookings.createPaymentIntent(bookingId);
    final secret = intent['clientSecret'];
    final paymentIntentId = intent['paymentIntentId'];
    if (secret is! String || paymentIntentId is! String) {
      throw StateError('The payment service returned an invalid response.');
    }
    await Stripe.instance.initPaymentSheet(
      paymentSheetParameters: SetupPaymentSheetParameters(
        paymentIntentClientSecret: secret,
        merchantDisplayName: 'TrailGear',
        style: ThemeMode.light,
      ),
    );
    await Stripe.instance.presentPaymentSheet();
    await _bookings.confirmPayment(bookingId, paymentIntentId);
    return PaymentResult.succeeded;
  }

  Future<PaymentResult> payForCheckout(
    BuildContext context,
    String checkoutId, {
    required double amount,
  }) async {
    if (!Env.useSimulatedPayments) {
      throw StateError('Multi-item checkout requires simulated payment mode.');
    }
    final succeeds = await _chooseLocalResult(context, amount);
    await _bookings.simulateEmulatorCheckout(checkoutId, succeeds: succeeds);
    return succeeds ? PaymentResult.succeeded : PaymentResult.failed;
  }

  Future<bool> _chooseLocalResult(BuildContext context, double amount) async {
    final succeeds = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => PopScope(
        canPop: false,
        child: AlertDialog(
          title: const Text('Local payment simulation'),
          content: Text(
            'This checkout is a local simulation for ${formatPhp(amount)}. '
            'No real money is charged. A simulated failure cancels the '
            'reservation and immediately releases its hold, so you can retry '
            'right away.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Simulate failure and release hold'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Simulate success'),
            ),
          ],
        ),
      ),
    );
    if (succeeds == null) {
      throw StateError('The local checkout was dismissed without a result.');
    }
    return succeeds;
  }
}
