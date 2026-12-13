// Processes single-booking and cart payments via simulated TrailGear Pay or Stripe.
import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_stripe/flutter_stripe.dart';

import '../config/env.dart';
import 'booking_service.dart';

enum PaymentResult { succeeded, failed }

// Routes booking checkouts through instant simulated payment or Stripe PaymentSheet.
class PaymentService {
  PaymentService({BookingService? bookings})
    : _bookings = bookings ?? BookingService();

  final BookingService _bookings;

  // Pays for a single booking using simulated mode or Stripe's PaymentSheet.
  Future<PaymentResult> payForBooking(
    BuildContext context,
    String bookingId, {
    required double amount,
  }) async {
    if (Env.useSimulatedPayments) {
      await _bookings.simulateEmulatorPayment(bookingId, succeeds: true);
      return PaymentResult.succeeded;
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

  // Settles all bookings in a multi-item cart checkout using simulated payment.
  Future<PaymentResult> payForCheckout(
    BuildContext context,
    String checkoutId, {
    required double amount,
  }) async {
    if (!Env.useSimulatedPayments) {
      throw StateError('Multi-item checkout requires instant TrailGear Pay mode.');
    }
    await _bookings.simulateEmulatorCheckout(checkoutId, succeeds: true);
    return PaymentResult.succeeded;
  }
}
