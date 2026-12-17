// Sign-in and registration screen supporting email/password, Google Sign-In, and optional selfie capture.
import 'package:camera/camera.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/env.dart';
import '../providers/auth_service_provider.dart';
import '../theme/app_colors.dart';
import '../utils/error_mapper.dart';
import '../widgets/profile_photo_picker.dart';
import '../widgets/topo_painter.dart';

// Displays the branded TrailGear login and account registration form.
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _name = TextEditingController();
  final _username = TextEditingController();
  final _phone = TextEditingController();
  final _bio = TextEditingController();
  XFile? _selfie;
  Uint8List? _selfieBytes;
  bool _registering = false;
  bool _busy = false;
  bool _googleBusy = false;
  bool _obscure = true;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _name.dispose();
    _username.dispose();
    _phone.dispose();
    _bio.dispose();
    super.dispose();
  }

  // Opens the photo picker sheet to capture, choose, or clear a registration selfie.
  Future<void> _pickPhoto() async {
    try {
      final result = await showProfilePhotoSheet(
        context,
        hasPhoto: _selfieBytes != null,
      );
      if (result == null || !mounted) return;
      if (result.removed) {
        _removeSelfie();
        return;
      }
      setState(() {
        _selfie = result.file;
        _selfieBytes = result.previewBytes;
      });
    } catch (error) {
      _showMessage('Could not load photo: ${ErrorMapper.message(error)}');
    }
  }

  void _removeSelfie() {
    setState(() {
      _selfie = null;
      _selfieBytes = null;
    });
  }

  // Validates form fields and runs either sign-in or new account registration.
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
    if (_registering &&
        _username.text.trim().replaceFirst(RegExp(r'^@+'), '').isEmpty) {
      _showMessage('Choose a username.');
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
          username: _username.text,
          phone: _phone.text,
          bio: _bio.text,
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

  // Starts Google Sign-In when not running in local emulator mode.
  Future<void> _googleSignIn() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _googleBusy = true;
    });
    try {
      final credential = await ref.read(authServiceProvider).signInWithGoogle();
      if (credential == null) {
        // User dismissed the Google account picker without selecting an account.
        return;
      }
    } on FirebaseAuthException catch (error) {
      _showMessage(
        'Google sign-in failed [${error.code}]: ${ErrorMapper.message(error)}',
      );
    } on PlatformException catch (error) {
      _showMessage(
        'Google sign-in failed [${error.code}]: ${ErrorMapper.message(error)}',
      );
    } catch (error) {
      _showMessage('Google sign-in failed: ${ErrorMapper.message(error)}');
    } finally {
      // Always clear loading flags so the button never stays stuck on cancel or error.
      if (mounted) {
        setState(() {
          _busy = false;
          _googleBusy = false;
        });
      }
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
                        TextField(
                          controller: _username,
                          decoration: const InputDecoration(
                            labelText: 'Username',
                            hintText: 'e.g. trail_explorer',
                            prefixIcon: Icon(Icons.alternate_email),
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _phone,
                          keyboardType: TextInputType.phone,
                          decoration: const InputDecoration(
                            labelText: 'Phone number (optional)',
                            prefixIcon: Icon(Icons.phone_outlined),
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _bio,
                          minLines: 1,
                          maxLines: 2,
                          textCapitalization: TextCapitalization.sentences,
                          decoration: const InputDecoration(
                            labelText: 'Bio (optional)',
                            prefixIcon: Icon(Icons.notes_outlined),
                            contentPadding: EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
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
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: kChalkWhite,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: kStoneBorder),
                          ),
                          child: Column(
                            children: [
                              Row(
                                children: [
                                  CircleAvatar(
                                    radius: 32,
                                    backgroundColor: kLightGreen,
                                    backgroundImage: _selfieBytes != null
                                        ? MemoryImage(_selfieBytes!)
                                        : null,
                                    child: _selfieBytes == null
                                        ? const Icon(
                                            Icons.person_outline,
                                            size: 32,
                                            color: kPineGreen,
                                          )
                                        : null,
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          _selfieBytes == null
                                              ? 'Profile selfie (optional)'
                                              : 'Selfie ready',
                                          style: const TextStyle(
                                            fontWeight: FontWeight.bold,
                                            color: kTrailCharcoal,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        const Text(
                                          'Stored as a 1:1 low-res JPEG with your profile.',
                                          style: TextStyle(
                                            color: kSlateMoss,
                                            fontSize: 12,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              Wrap(
                                spacing: 10,
                                runSpacing: 8,
                                alignment: WrapAlignment.center,
                                children: [
                                  OutlinedButton.icon(
                                    onPressed: _busy ? null : _pickPhoto,
                                    icon: const Icon(
                                      Icons.add_a_photo_outlined,
                                      size: 18,
                                    ),
                                    label: Text(
                                      _selfieBytes == null
                                          ? 'Add Photo'
                                          : 'Retake / Change',
                                    ),
                                  ),
                                  if (_selfieBytes != null)
                                    TextButton.icon(
                                      onPressed: _busy ? null : _removeSelfie,
                                      style: TextButton.styleFrom(
                                        foregroundColor: kAlertRed,
                                      ),
                                      icon: const Icon(
                                        Icons.delete_outline,
                                        size: 18,
                                      ),
                                      label: const Text('Remove'),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 20),
                      ElevatedButton.icon(
                        onPressed: _busy ? null : _submit,
                        icon: (_busy && !_googleBusy)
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
                          _registering ? 'Create account' : 'Sign in',
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (!Env.isLocalMode) ...[
                        OutlinedButton.icon(
                          onPressed: _busy ? null : _googleSignIn,
                          icon: _googleBusy
                              ? const SizedBox.square(
                                  dimension: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.g_mobiledata, size: 24),
                          label: Text(
                            _googleBusy
                                ? 'Signing in with Google...'
                                : 'Continue with Google',
                          ),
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
