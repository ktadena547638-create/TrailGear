// Converts Firebase, Google Sign-In, Stripe, and platform errors into user-friendly messages.
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/services.dart';
import 'package:flutter_stripe/flutter_stripe.dart';

// Translates raw exceptions into short messages safe to display in the UI.
class ErrorMapper {
  const ErrorMapper._();

  // Maps common auth, platform, Firebase, and Stripe errors to plain-English text.
  static String message(Object error) {
    if (error is FirebaseAuthException) {
      return switch (error.code) {
        'email-already-in-use' =>
          (error.message != null &&
                  error.message!.trim().isNotEmpty &&
                  !error.message!.contains('already in use by another account'))
              ? error.message!.trim()
              : 'This email already has a login. Sign in instead to continue, or reset your password.',
        'invalid-email' => 'Enter a valid email address.',
        'invalid-credential' ||
        'wrong-password' ||
        'user-not-found' => 'The email or password is incorrect.',
        'weak-password' => 'Choose a stronger password (at least 6 characters).',
        'account-exists-with-different-credential' =>
          'An account already exists with the same email using a different sign-in method.',
        'operation-not-allowed' =>
          'This sign-in method is not enabled in Firebase Authentication.',
        'user-disabled' => 'This account has been disabled.',
        'network-request-failed' =>
          'Network error. Check your connection and try again.',
        'too-many-requests' => 'Too many attempts. Please wait and try again.',
        _ => error.message?.trim().isNotEmpty == true
            ? '${error.message} (${error.code})'
            : 'Authentication failed (${error.code}). Try again.',
      };
    }
    if (error is PlatformException) {
      final msg = error.message?.trim() ?? '';
      if (error.code == 'sign_in_canceled' || error.code == 'canceled') {
        return 'Google Sign-In was canceled.';
      }
      // Surface a clear hint when Google Sign-In fails due to a missing SHA-1 fingerprint.
      if (error.code == 'sign_in_failed' &&
          (msg.contains('10') || msg.contains('12500'))) {
        return 'Google Sign-In configuration error (ApiException 10): verify SHA-1 fingerprint and OAuth client in Firebase Console.';
      }
      if (error.code == 'network_error') {
        return 'Network error during Google Sign-In. Check your connection and try again.';
      }
      if (error.code == 'sign_in_required') {
        return 'Select a Google account to continue.';
      }
      return msg.isNotEmpty ? '$msg (${error.code})' : 'Platform error (${error.code}).';
    }
    if (error is FirebaseException) {
      return error.message?.trim().isNotEmpty == true
          ? error.message!
          : 'A Firebase service is temporarily unavailable (${error.code}).';
    }
    if (error is StripeException) {
      return error.error.localizedMessage ??
          error.error.message ??
          'Payment could not be completed.';
    }
    if (error is FormatException) return error.message;
    if (error is ArgumentError) return '${error.message}';
    if (error is StateError) return error.message;
    return error.toString();
  }
}
