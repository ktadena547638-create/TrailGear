import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_stripe/flutter_stripe.dart';

class ErrorMapper {
  const ErrorMapper._();

  static String message(Object error) {
    if (error is FirebaseAuthException) {
      return switch (error.code) {
        'email-already-in-use' => 'An account already uses this email.',
        'invalid-email' => 'Enter a valid email address.',
        'invalid-credential' ||
        'wrong-password' ||
        'user-not-found' => 'The email or password is incorrect.',
        'weak-password' => 'Choose a stronger password.',
        'network-request-failed' => 'Check your connection and try again.',
        'too-many-requests' => 'Too many attempts. Try again later.',
        _ => 'Authentication failed (${error.code}). Try again.',
      };
    }
    if (error is FirebaseException) {
      return error.message?.trim().isNotEmpty == true
          ? error.message!
          : 'A Firebase service is temporarily unavailable.';
    }
    if (error is StripeException) {
      return error.error.localizedMessage ??
          error.error.message ??
          'Payment could not be completed.';
    }
    if (error is StateError) return error.message;
    return 'Something went wrong. Please try again.';
  }
}
