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
  final _signInFormKey = GlobalKey<FormState>();
  final _registerFormKey = GlobalKey<FormState>();

  final _signInEmail = TextEditingController();
  final _signInPassword = TextEditingController();
  final _signInEmailFocus = FocusNode();
  final _signInPasswordFocus = FocusNode();

  final _registerName = TextEditingController();
  final _registerUsername = TextEditingController();
  final _registerPhone = TextEditingController();
  final _registerBio = TextEditingController();
  final _registerEmail = TextEditingController();
  final _registerPassword = TextEditingController();
  final _registerNameFocus = FocusNode();
  final _registerUsernameFocus = FocusNode();
  final _registerPhoneFocus = FocusNode();
  final _registerBioFocus = FocusNode();
  final _registerEmailFocus = FocusNode();
  final _registerPasswordFocus = FocusNode();

  XFile? _selfie;
  Uint8List? _selfieBytes;
  bool _registering = false;
  bool _busy = false;
  bool _googleBusy = false;
  bool _signInObscure = true;
  bool _registerObscure = true;

  @override
  void dispose() {
    _signInEmail.dispose();
    _signInPassword.dispose();
    _signInEmailFocus.dispose();
    _signInPasswordFocus.dispose();

    _registerName.dispose();
    _registerUsername.dispose();
    _registerPhone.dispose();
    _registerBio.dispose();
    _registerEmail.dispose();
    _registerPassword.dispose();
    _registerNameFocus.dispose();
    _registerUsernameFocus.dispose();
    _registerPhoneFocus.dispose();
    _registerBioFocus.dispose();
    _registerEmailFocus.dispose();
    _registerPasswordFocus.dispose();
    super.dispose();
  }

  void _switchTab(bool registering) {
    if (_registering == registering || _busy) return;
    FocusScope.of(context).unfocus();
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    _signInFormKey.currentState?.reset();
    _registerFormKey.currentState?.reset();
    setState(() => _registering = registering);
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

  String? _validateEmail(String? value) {
    final clean = (value ?? '').trim().toLowerCase();
    if (clean.isEmpty) return 'Enter your email address.';
    final emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
    if (!emailPattern.hasMatch(clean)) return 'Enter a valid email address.';
    return null;
  }

  // Validates form fields and runs either sign-in or new account registration.
  Future<void> _submit() async {
    if (_busy) return;
    final formKey = _registering ? _registerFormKey : _signInFormKey;
    if (!(formKey.currentState?.validate() ?? false)) {
      return;
    }
    setState(() => _busy = true);
    try {
      final service = ref.read(authServiceProvider);
      if (_registering) {
        final result = await service.register(
          email: _registerEmail.text.trim().toLowerCase(),
          password: _registerPassword.text,
          displayName: _registerName.text.trim(),
          username: _registerUsername.text.trim(),
          phone: _registerPhone.text.trim(),
          bio: _registerBio.text.trim(),
          selfie: _selfie,
        );
        if (result.selfieUploadFailed && mounted) {
          _showMessage(
            'Account created! Profile photo upload failed — you can add it later in Profile.',
          );
        }
      } else {
        await service.signIn(
          _signInEmail.text.trim().toLowerCase(),
          _signInPassword.text,
        );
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
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), backgroundColor: kPineGreen),
      );
  }

  // Sends a password reset email so users with an existing login can recover access.
  Future<void> _sendPasswordReset() async {
    if (_busy) return;
    final email = _signInEmail.text.trim().toLowerCase();
    if (email.isEmpty) {
      _showMessage('Enter your email address first to reset your password.');
      return;
    }
    setState(() => _busy = true);
    try {
      await ref.read(authServiceProvider).sendPasswordResetEmail(email);
      _showMessage(
        'Password reset email sent to $email. Check your inbox, then sign in.',
      );
    } catch (error) {
      _showMessage('Could not send reset email: ${ErrorMapper.message(error)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kChalkWhite,
      body: SafeArea(
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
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
                        onSelectionChanged: (value) => _switchTab(value.first),
                      ),
                      const SizedBox(height: 20),
                      if (_registering)
                        Form(
                          key: _registerFormKey,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              TextFormField(
                                key: const ValueKey('register-name-field'),
                                controller: _registerName,
                                focusNode: _registerNameFocus,
                                textCapitalization: TextCapitalization.words,
                                textInputAction: TextInputAction.next,
                                validator: (value) =>
                                    (value ?? '').trim().isEmpty
                                    ? 'Enter your full name.'
                                    : null,
                                decoration: const InputDecoration(
                                  labelText: 'Full name',
                                  prefixIcon: Icon(Icons.person_outline),
                                ),
                              ),
                              const SizedBox(height: 12),
                              TextFormField(
                                key: const ValueKey('register-username-field'),
                                controller: _registerUsername,
                                focusNode: _registerUsernameFocus,
                                textInputAction: TextInputAction.next,
                                validator: (value) =>
                                    (value ?? '')
                                        .trim()
                                        .replaceFirst(RegExp(r'^@+'), '')
                                        .isEmpty
                                    ? 'Choose a username.'
                                    : null,
                                decoration: const InputDecoration(
                                  labelText: 'Username',
                                  hintText: 'e.g. trail_explorer',
                                  prefixIcon: Icon(Icons.alternate_email),
                                ),
                              ),
                              const SizedBox(height: 12),
                              TextFormField(
                                key: const ValueKey('register-phone-field'),
                                controller: _registerPhone,
                                focusNode: _registerPhoneFocus,
                                keyboardType: TextInputType.phone,
                                textInputAction: TextInputAction.next,
                                decoration: const InputDecoration(
                                  labelText: 'Phone (optional)',
                                  prefixIcon: Icon(Icons.phone_outlined),
                                ),
                              ),
                              const SizedBox(height: 12),
                              TextFormField(
                                key: const ValueKey('register-bio-field'),
                                controller: _registerBio,
                                focusNode: _registerBioFocus,
                                minLines: 1,
                                maxLines: 2,
                                textCapitalization:
                                    TextCapitalization.sentences,
                                textInputAction: TextInputAction.next,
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
                              TextFormField(
                                key: const ValueKey('register-email-field'),
                                controller: _registerEmail,
                                focusNode: _registerEmailFocus,
                                keyboardType: TextInputType.emailAddress,
                                textInputAction: TextInputAction.next,
                                autofillHints: const [AutofillHints.email],
                                validator: _validateEmail,
                                decoration: const InputDecoration(
                                  labelText: 'Email address',
                                  prefixIcon: Icon(Icons.mail_outline),
                                ),
                              ),
                              const SizedBox(height: 12),
                              TextFormField(
                                key: const ValueKey('register-password-field'),
                                controller: _registerPassword,
                                focusNode: _registerPasswordFocus,
                                obscureText: _registerObscure,
                                autofillHints: const [
                                  AutofillHints.newPassword,
                                ],
                                validator: (value) =>
                                    (value ?? '').length < 6
                                    ? 'Password must be at least 6 characters.'
                                    : null,
                                decoration: InputDecoration(
                                  labelText: 'Password',
                                  prefixIcon: const Icon(Icons.lock_outline),
                                  suffixIcon: IconButton(
                                    onPressed: () => setState(
                                      () =>
                                          _registerObscure = !_registerObscure,
                                    ),
                                    icon: Icon(
                                      _registerObscure
                                          ? Icons.visibility_outlined
                                          : Icons.visibility_off_outlined,
                                    ),
                                  ),
                                ),
                              ),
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
                                            onPressed: _busy
                                                ? null
                                                : _removeSelfie,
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
                          ),
                        )
                      else
                        Form(
                          key: _signInFormKey,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              TextFormField(
                                key: const ValueKey('signin-email-field'),
                                controller: _signInEmail,
                                focusNode: _signInEmailFocus,
                                keyboardType: TextInputType.emailAddress,
                                textInputAction: TextInputAction.next,
                                autofillHints: const [AutofillHints.email],
                                validator: _validateEmail,
                                decoration: const InputDecoration(
                                  labelText: 'Email address',
                                  prefixIcon: Icon(Icons.mail_outline),
                                ),
                              ),
                              const SizedBox(height: 12),
                              TextFormField(
                                key: const ValueKey('signin-password-field'),
                                controller: _signInPassword,
                                focusNode: _signInPasswordFocus,
                                obscureText: _signInObscure,
                                autofillHints: const [AutofillHints.password],
                                validator: (value) => (value ?? '').isEmpty
                                    ? 'Enter your password.'
                                    : null,
                                decoration: InputDecoration(
                                  labelText: 'Password',
                                  prefixIcon: const Icon(Icons.lock_outline),
                                  suffixIcon: IconButton(
                                    onPressed: () => setState(
                                      () => _signInObscure = !_signInObscure,
                                    ),
                                    icon: Icon(
                                      _signInObscure
                                          ? Icons.visibility_outlined
                                          : Icons.visibility_off_outlined,
                                    ),
                                  ),
                                ),
                              ),
                              Align(
                                alignment: Alignment.centerRight,
                                child: TextButton(
                                  onPressed: _busy ? null : _sendPasswordReset,
                                  style: TextButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 4,
                                    ),
                                    minimumSize: Size.zero,
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  child: const Text(
                                    'Forgot password?',
                                    style: TextStyle(fontSize: 12.5),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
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
                        'Staff access is granted by an administrator.',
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
