import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trailgear_project/screens/login_screen.dart';
import 'package:trailgear_project/utils/error_mapper.dart';

void main() {
  testWidgets(
    'LoginScreen isolates Sign in and Register form state and clears errors on tab switch',
    (tester) async {
      tester.view.physicalSize = const Size(320, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const ProviderScope(child: MaterialApp(home: LoginScreen())),
      );
      await tester.pumpAndSettle();

      // Sign in tab has Forgot password? and updated staff copy.
      expect(find.text('Forgot password?'), findsOneWidget);
      expect(
        find.text('Staff access is granted by an administrator.'),
        findsOneWidget,
      );
      expect(find.textContaining('Vendor access'), findsNothing);

      // Trigger validation error on Sign in, then switch to Register.
      await tester.tap(find.widgetWithText(ElevatedButton, 'Sign in'));
      await tester.pump();
      expect(find.text('Enter your email address.'), findsOneWidget);

      await tester.tap(find.text('Register'));
      await tester.pumpAndSettle();

      // Forgot password? is hidden on Register and Phone (optional) is concise.
      expect(find.text('Forgot password?'), findsNothing);
      expect(find.text('Phone (optional)'), findsOneWidget);
      expect(find.text('Enter your email address.'), findsNothing);

      // Type into Register email & password.
      await tester.enterText(
        find.byKey(const ValueKey('register-email-field')),
        'newuser@trailgear.ph',
      );
      await tester.enterText(
        find.byKey(const ValueKey('register-password-field')),
        'secret123',
      );

      // Switch back to Sign in: Register values must NOT leak into Sign in.
      await tester.ensureVisible(find.text('Sign in'));
      await tester.tap(find.text('Sign in'));
      await tester.pumpAndSettle();

      final signInEmailField = tester.widget<TextFormField>(
        find.byKey(const ValueKey('signin-email-field')),
      );
      final signInPasswordField = tester.widget<TextFormField>(
        find.byKey(const ValueKey('signin-password-field')),
      );
      expect(signInEmailField.controller?.text, isEmpty);
      expect(signInPasswordField.controller?.text, isEmpty);
    },
  );

  test('ErrorMapper maps auth error codes to plain-English messages', () {
    expect(
      ErrorMapper.message(FirebaseAuthException(code: 'invalid-email')),
      'Enter a valid email address.',
    );
    expect(
      ErrorMapper.message(FirebaseAuthException(code: 'weak-password')),
      'Choose a stronger password (at least 6 characters).',
    );
    expect(
      ErrorMapper.message(FirebaseAuthException(code: 'too-many-requests')),
      'Too many attempts. Please wait and try again.',
    );
    expect(
      ErrorMapper.message(
        FirebaseAuthException(code: 'network-request-failed'),
      ),
      'Network error. Check your connection and try again.',
    );
    expect(
      ErrorMapper.message(
        FirebaseAuthException(
          code: 'email-already-in-use',
          message:
              'This account is already registered and active. Switch to Sign in to access it.',
        ),
      ),
      'This account is already registered and active. Switch to Sign in to access it.',
    );
  });
}
