import 'package:camera/camera.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../config/env.dart';
import '../providers/auth_service_provider.dart';
import '../theme/app_colors.dart';
import '../utils/error_mapper.dart';
import '../widgets/topo_painter.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _name = TextEditingController();
  XFile? _selfie;
  bool _registering = false;
  bool _busy = false;
  bool _obscure = true;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _captureSelfie() async {
    final selfie = await context.push<XFile?>('/selfie');
    if (selfie != null && mounted) setState(() => _selfie = selfie);
  }

  Future<void> _submit() async {
    if (_busy) return;
    if (_email.text.trim().isEmpty || _password.text.isEmpty) {
      _showMessage('Enter your email address and password.');
      return;
    }
    if (_registering && _name.text.trim().isEmpty) {
      _showMessage('Enter your full name.');
      return;
    }
    setState(() => _busy = true);
    try {
      final service = ref.read(authServiceProvider);
      if (_registering) {
        await service.register(
          email: _email.text,
          password: _password.text,
          displayName: _name.text,
          selfie: _selfie,
        );
      } else {
        await service.signIn(_email.text, _password.text);
      }
    } catch (error) {
      final localUserMissing =
          Env.isLocalMode &&
          error is FirebaseAuthException &&
          error.code == 'user-not-found';
      _showMessage(
        localUserMissing
            ? 'Could not sign in: this local demo account is not seeded. Start the emulators, then run `npm --prefix functions run seed:demo` (or `seed:admin` for the admin account).'
            : 'Could not ${_registering ? 'register' : 'sign in'}: ${ErrorMapper.message(error)}',
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _googleSignIn() async {
    setState(() => _busy = true);
    try {
      await ref.read(authServiceProvider).signInWithGoogle();
    } catch (error) {
      _showMessage('Google sign-in failed: ${ErrorMapper.message(error)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: kPineGreen),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kChalkWhite,
      body: SafeArea(
        child: SingleChildScrollView(
          child: Column(
            children: [
              SizedBox(
                height: 220,
                width: double.infinity,
                child: DecoratedBox(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      colors: [Color(0xFF123020), kPineGreen],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                  ),
                  child: Stack(
                    children: [
                      const Positioned.fill(
                        child: CustomPaint(painter: TopoPainter()),
                      ),
                      Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Container(
                              width: 76,
                              height: 76,
                              decoration: BoxDecoration(
                                color: kPureWhite.withValues(alpha: 0.15),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: kPureWhite.withValues(alpha: 0.4),
                                  width: 2,
                                ),
                              ),
                              child: const Icon(
                                Icons.terrain,
                                size: 42,
                                color: kPureWhite,
                              ),
                            ),
                            const SizedBox(height: 12),
                            const Text(
                              'TRAILGEAR',
                              maxLines: 1,
                              softWrap: false,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: kPureWhite,
                                fontSize: 26,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 3,
                              ),
                            ),
                            const Text(
                              'Outdoor Equipment Rental Network',
                              maxLines: 1,
                              softWrap: false,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Color(0xBBFFFFFF),
                                fontSize: 12,
                                letterSpacing: 1,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(20),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: kPureWhite,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: kStoneBorder),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.06),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SegmentedButton<bool>(
                        segments: const [
                          ButtonSegment(value: false, label: Text('Sign in')),
                          ButtonSegment(value: true, label: Text('Register')),
                        ],
                        selected: {_registering},
                        onSelectionChanged: (value) =>
                            setState(() => _registering = value.first),
                      ),
                      const SizedBox(height: 20),
                      if (_registering) ...[
                        TextField(
                          controller: _name,
                          textCapitalization: TextCapitalization.words,
                          decoration: const InputDecoration(
                            labelText: 'Full name',
                            prefixIcon: Icon(Icons.person_outline),
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      TextField(
                        controller: _email,
                        keyboardType: TextInputType.emailAddress,
                        autofillHints: const [AutofillHints.email],
                        decoration: const InputDecoration(
                          labelText: 'Email address',
                          prefixIcon: Icon(Icons.mail_outline),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _password,
                        obscureText: _obscure,
                        autofillHints: [
                          _registering
                              ? AutofillHints.newPassword
                              : AutofillHints.password,
                        ],
                        decoration: InputDecoration(
                          labelText: 'Password',
                          prefixIcon: const Icon(Icons.lock_outline),
                          suffixIcon: IconButton(
                            onPressed: () =>
                                setState(() => _obscure = !_obscure),
                            icon: Icon(
                              _obscure
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                          ),
                        ),
                      ),
                      if (_registering) ...[
                        const SizedBox(height: 16),
                        OutlinedButton.icon(
                          onPressed: _busy ? null : _captureSelfie,
                          icon: Icon(
                            _selfie == null
                                ? Icons.camera_front
                                : Icons.check_circle_outline,
                          ),
                          label: Text(
                            _selfie == null
                                ? 'Capture front-camera selfie'
                                : 'Selfie captured',
                          ),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'Selfie is optional. Captured JPEGs stay in the local Firebase project.',
                          style: TextStyle(color: kSlateMoss, fontSize: 12),
                        ),
                      ],
                      const SizedBox(height: 20),
                      ElevatedButton.icon(
                        onPressed: _busy ? null : _submit,
                        icon: _busy
                            ? const SizedBox.square(
                                dimension: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : Icon(
                                _registering ? Icons.how_to_reg : Icons.login,
                              ),
                        label: Text(
                          _registering ? 'Create renter account' : 'Sign in',
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (!Env.isLocalMode) ...[
                        OutlinedButton.icon(
                          onPressed: _busy ? null : _googleSignIn,
                          icon: const Icon(Icons.g_mobiledata, size: 24),
                          label: const Text('Continue with Google'),
                        ),
                        const SizedBox(height: 12),
                      ],
                      const Text(
                        'Vendor access is granted by an administrator.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: kSlateMoss, fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
