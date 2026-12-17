// Handles email and Google sign-in, registration, sign-out, and user role lookup.
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show ValueNotifier, kIsWeb;
import 'package:google_sign_in/google_sign_in.dart';

import '../config/env.dart';
import 'cloudinary_selfie_service.dart';
import 'notification_service.dart';

// Result returned by AuthService.register so callers know if an optional selfie upload failed.
class RegistrationResult {
  const RegistrationResult({
    required this.credential,
    this.selfieUploadFailed = false,
  });

  final UserCredential credential;
  final bool selfieUploadFailed;
}

// Manages authentication flows and keeps user profile documents in sync.
class AuthService {
  AuthService({
    FirebaseAuth? auth,
    FirebaseFirestore? firestore,
    GoogleSignIn? googleSignIn,
    CloudinarySelfieService? selfies,
  }) : _auth = auth ?? FirebaseAuth.instance,
       _firestore = firestore ?? FirebaseFirestore.instance,
       // Preserve the injectable public parameter while deferring client creation.
       // ignore: prefer_initializing_formals
       _googleSignIn = googleSignIn,
       _selfies = selfies ?? CloudinarySelfieService(auth: auth);

  final FirebaseAuth _auth;
  final FirebaseFirestore _firestore;
  GoogleSignIn? _googleSignIn;
  final CloudinarySelfieService _selfies;
  final ValueNotifier<bool> authTransitionInProgress = ValueNotifier<bool>(
    false,
  );
  String? _cachedClaimsUid;
  Map<String, dynamic>? _cachedClaims;

  // Web OAuth client ID (client_type: 3) from android/app/google-services.json
  // so Android/iOS Google Sign-In always mints an idToken for Firebase Auth.
  static const _googleServerClientId =
      '179878212521-ajovetnabd5ubk34s7qrer8m6c20id9e.apps.googleusercontent.com';

  GoogleSignIn get _googleSignInClient => _googleSignIn ??= GoogleSignIn(
        scopes: const ['email', 'profile'],
        serverClientId: kIsWeb ? null : _googleServerClientId,
      );

  Stream<User?> get authChanges => _auth.authStateChanges();

  void _clearClaimsCache() {
    _cachedClaimsUid = null;
    _cachedClaims = null;
  }

  bool _isBlacklisted(Map<String, dynamic> data) =>
      data['isBlacklisted'] == true || data['status'] == 'blacklisted';

  // Assigns admin to the very first registered user, and renter to everyone after.
  Future<String> _resolveInitialRole() async {
    try {
      final existingAdmins = await _firestore
          .collection('users')
          .where('role', isEqualTo: 'admin')
          .limit(1)
          .get();
      return existingAdmins.docs.isEmpty ? 'admin' : 'renter';
    } catch (_) {
      return 'renter';
    }
  }

  // Generates a random 6-digit public ID and checks Firestore to avoid collisions.
  Future<String> _generateUniquePublicId() async {
    final random = math.Random.secure();
    for (var attempt = 0; attempt < 6; attempt++) {
      final candidate = (100000 + random.nextInt(900000)).toString();
      try {
        final existing = await _firestore
            .collection('users')
            .where('publicId', isEqualTo: candidate)
            .limit(1)
            .get();
        if (existing.docs.isEmpty) return candidate;
      } catch (_) {
        return candidate;
      }
    }
    return (100000 + random.nextInt(900000)).toString();
  }

  // Signs in with email and password, blocking blacklisted accounts and restoring removed ones.
  Future<UserCredential> signIn(String email, String password) async {
    _clearClaimsCache();
    final cleanEmail = email.trim().toLowerCase();
    authTransitionInProgress.value = true;
    try {
      final credential = await _auth.signInWithEmailAndPassword(
        email: cleanEmail,
        password: password,
      );
      final user = credential.user;
      if (user != null) {
        final userRef = _firestore.collection('users').doc(user.uid);
        final existing = await userRef.get(
          const GetOptions(source: Source.server),
        );
        final existingData = existing.data() ?? const <String, dynamic>{};
        if (existing.exists && _isBlacklisted(existingData)) {
          await _auth.signOut();
          throw StateError(
            'This account has been suspended by an administrator.',
          );
        }
        final wasDeleted = existing.exists && existingData['isDeleted'] == true;
        if (!existing.exists || wasDeleted) {
          if (wasDeleted) {
            await userRef.delete();
          }
          NotificationService.clearPopupTrackingForUser(user.uid);
          await NotificationService().purgeUserNotifications(user.uid);
          final initialRole = wasDeleted
              ? 'renter'
              : await _resolveInitialRole();
          final publicId = await _generateUniquePublicId();
          final fallbackName = user.displayName?.trim().isNotEmpty == true
              ? user.displayName!.trim()
              : 'TrailGear user';
          await userRef.set({
            'uid': user.uid,
            'email': user.email ?? cleanEmail,
            'displayName': fallbackName,
            'role': initialRole,
            'publicId': publicId,
            'status': 'active',
            'profileCompleted': false,
            'profileCreatedAt': FieldValue.serverTimestamp(),
            'notificationsClearedAt': FieldValue.serverTimestamp(),
            'createdAt': FieldValue.serverTimestamp(),
            'updatedAt': FieldValue.serverTimestamp(),
          });
          return credential;
        }
        // Backfill role or publicId, and migrate legacy vendor role to staff.
        final existingRole = existingData['role'] as String?;
        final existingPublicId = existingData['publicId'] as String?;
        final needsRoleMigration = existingRole == 'vendor';
        if (existingRole == null ||
            existingRole.isEmpty ||
            needsRoleMigration ||
            existingPublicId == null ||
            existingPublicId.isEmpty) {
          final initialRole = (existingRole == null || existingRole.isEmpty)
              ? await _resolveInitialRole()
              : (needsRoleMigration ? 'staff' : existingRole);
          final publicId =
              (existingPublicId == null || existingPublicId.isEmpty)
              ? await _generateUniquePublicId()
              : existingPublicId;
          await userRef.set({
            'uid': user.uid,
            'email': user.email ?? cleanEmail,
            if ((existingData['displayName'] as String?)?.isNotEmpty != true)
              'displayName': user.displayName ?? 'TrailGear user',
            'role': initialRole,
            'publicId': publicId,
            'updatedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));
        }
      }
      return credential;
    } finally {
      authTransitionInProgress.value = false;
    }
  }

  // Creates a Firebase Auth account, writes the Firestore profile first, then uploads any selfie.
  Future<RegistrationResult> register({
    required String email,
    required String password,
    required String displayName,
    required String username,
    String phone = '',
    String bio = '',
    XFile? selfie,
  }) async {
    final cleanEmail = email.trim().toLowerCase();
    final cleanName = displayName.trim();
    final cleanUsername = username.trim().replaceFirst(RegExp(r'^@+'), '');
    final cleanPhone = phone.trim();
    final cleanBio = bio.trim();
    if (cleanEmail.isEmpty) {
      throw ArgumentError('Enter a valid email address.');
    }
    if (cleanName.isEmpty) {
      throw ArgumentError('Enter your full name.');
    }
    if (cleanUsername.isEmpty) {
      throw ArgumentError('Choose a username.');
    }
    if (password.length < 6) {
      throw ArgumentError('Password must be at least 6 characters.');
    }

    authTransitionInProgress.value = true;
    try {
      late final UserCredential credential;
      var createdNewAuthUser = false;
      var isReRegistration = false;
      try {
        credential = await _auth.createUserWithEmailAndPassword(
          email: cleanEmail,
          password: password,
        );
        createdNewAuthUser = true;
      } on FirebaseAuthException catch (error) {
        if (error.code != 'email-already-in-use') rethrow;
        isReRegistration = true;
        try {
          credential = await _auth.signInWithEmailAndPassword(
            email: cleanEmail,
            password: password,
          );
        } on FirebaseAuthException catch (signInError) {
          if (signInError.code == 'wrong-password' ||
              signInError.code == 'invalid-credential') {
            throw FirebaseAuthException(
              code: 'email-already-in-use',
              message:
                  'This email still has a Firebase login with a different password. Use Sign in → Forgot password? to reset and recover it, or delete the login in Firebase Console → Authentication → Users to register with a brand-new password.',
            );
          }
          rethrow;
        }
        final existingUser = credential.user!;
        final existingRef = _firestore
            .collection('users')
            .doc(existingUser.uid);
        final existingSnap = await existingRef.get(
          const GetOptions(source: Source.server),
        );
        final existingData = existingSnap.data() ?? const <String, dynamic>{};
        if (existingSnap.exists && _isBlacklisted(existingData)) {
          await _auth.signOut();
          throw StateError(
            'This account has been suspended by an administrator.',
          );
        }
        if (existingSnap.exists && existingData['isDeleted'] != true) {
          await _auth.signOut();
          throw FirebaseAuthException(
            code: 'email-already-in-use',
            message:
                'This account is already registered and active. Switch to Sign in to access it.',
          );
        }
        if (existingSnap.exists && existingData['isDeleted'] == true) {
          await existingRef.delete();
        }
      }
      final user = credential.user!;
      try {
        await user.updateDisplayName(cleanName);
        NotificationService.clearPopupTrackingForUser(user.uid);
        await NotificationService().purgeUserNotifications(user.uid);
        final initialRole = isReRegistration
            ? 'renter'
            : await _resolveInitialRole();
        final publicId = await _generateUniquePublicId();
        await _firestore.collection('users').doc(user.uid).set({
          'uid': user.uid,
          'email': user.email ?? cleanEmail,
          'displayName': cleanName,
          'username': cleanUsername,
          if (cleanPhone.isNotEmpty) 'phone': cleanPhone,
          if (cleanBio.isNotEmpty) 'bio': cleanBio,
          'selfieUrl': '',
          'role': initialRole,
          'publicId': publicId,
          'status': 'active',
          'profileCompleted': true,
          'profileCreatedAt': FieldValue.serverTimestamp(),
          'notificationsClearedAt': FieldValue.serverTimestamp(),
          'createdAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        });
        await user.getIdToken(true);
        _clearClaimsCache();
      } catch (error) {
        // Roll back partial profile or auth account if creating the Firestore profile fails.
        final cleanupErrors = <Object>[];
        try {
          await _firestore.collection('users').doc(user.uid).delete();
        } catch (cleanupError) {
          cleanupErrors.add(cleanupError);
        }
        if (createdNewAuthUser) {
          try {
            await user.delete();
          } catch (cleanupError) {
            cleanupErrors.add(cleanupError);
          }
        } else {
          try {
            await _auth.signOut();
          } catch (cleanupError) {
            cleanupErrors.add(cleanupError);
          }
        }
        if (cleanupErrors.isNotEmpty) {
          throw StateError(
            'Registration failed: $error. Account cleanup also failed: ${cleanupErrors.join('; ')}',
          );
        }
        rethrow;
      }

      // Upload optional selfie after the Firestore profile is safely persisted.
      var selfieUploadFailed = false;
      if (selfie != null) {
        try {
          final uploadedSelfie = await _selfies.uploadSelfie(user.uid, selfie);
          await _firestore.collection('users').doc(user.uid).set({
            'uid': user.uid,
            'selfieUrl': uploadedSelfie.url,
            'updatedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));
        } catch (_) {
          selfieUploadFailed = true;
        }
      }
      return RegistrationResult(
        credential: credential,
        selfieUploadFailed: selfieUploadFailed,
      );
    } finally {
      authTransitionInProgress.value = false;
    }
  }

  // Sends a password reset email so users with an existing Auth login can recover access.
  Future<void> sendPasswordResetEmail(String email) async {
    final trimmed = email.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('Enter your email address first.');
    }
    await _auth.sendPasswordResetEmail(email: trimmed);
  }

  // Signs in with Google, creates or updates the user profile, and checks account status.
  Future<UserCredential?> signInWithGoogle() async {
    if (Env.isLocalMode) {
      throw StateError('Google sign-in is disabled in the local demo.');
    }
    final account = await _googleSignInClient.signIn();
    if (account == null) {
      return null;
    }
    authTransitionInProgress.value = true;
    try {
      final tokens = await account.authentication;
      if (tokens.idToken == null && tokens.accessToken == null) {
        throw StateError(
          'Google Sign-In did not return an auth token. Verify your SHA-1 fingerprint and OAuth client in Firebase Console.',
        );
      }
      final credential = GoogleAuthProvider.credential(
        accessToken: tokens.accessToken,
        idToken: tokens.idToken,
      );
      final result = await _auth.signInWithCredential(credential);
      _clearClaimsCache();
      final user = result.user!;
      final userRef = _firestore.collection('users').doc(user.uid);
      final existing = await userRef.get(
        const GetOptions(source: Source.server),
      );
      var existingData = existing.data() ?? const <String, dynamic>{};
      if (existing.exists && _isBlacklisted(existingData)) {
        await signOut();
        throw StateError('This account has been suspended by an administrator.');
      }
      final wasDeleted = existing.exists && existingData['isDeleted'] == true;
      var docExists = existing.exists;
      if (wasDeleted) {
        await userRef.delete();
        docExists = false;
        existingData = const <String, dynamic>{};
      }
      if (!docExists) {
        NotificationService.clearPopupTrackingForUser(user.uid);
        await NotificationService().purgeUserNotifications(user.uid);
      }
      final rawExistingRole = existingData['role'] as String?;
      final hasExistingRole = docExists && rawExistingRole?.isNotEmpty == true;
      // Only check for first-ever admin on brand-new user creation; removed
      // or existing docs without a role must default to 'renter'.
      final initialRole = hasExistingRole
          ? (rawExistingRole == 'vendor' ? 'staff' : rawExistingRole!)
          : ((docExists || wasDeleted) ? 'renter' : await _resolveInitialRole());
      final needsRoleMigration = rawExistingRole == 'vendor';
      final existingPublicId = existingData['publicId'] as String?;
      final publicId = (existingPublicId == null || existingPublicId.isEmpty)
          ? await _generateUniquePublicId()
          : existingPublicId;
      final hasSelfieField = existingData.containsKey('selfieUrl');
      // Safely fall back when Google accounts omit displayName or photoURL.
      final userDisplayName = user.displayName?.trim();
      final accountDisplayName = account.displayName?.trim();
      final resolvedDisplayName =
          (userDisplayName != null && userDisplayName.isNotEmpty)
          ? userDisplayName
          : (accountDisplayName != null && accountDisplayName.isNotEmpty)
          ? accountDisplayName
          : 'TrailGear user';
      final photoUrl = user.photoURL?.trim();
      final hasPhotoUrl = photoUrl != null && photoUrl.isNotEmpty;
      await userRef.set({
        'uid': user.uid,
        'email': user.email,
        if ((existingData['displayName'] as String?)?.trim().isNotEmpty != true)
          'displayName': resolvedDisplayName,
        if (!hasSelfieField && hasPhotoUrl) 'selfieUrl': photoUrl,
        if (!hasExistingRole || needsRoleMigration) 'role': initialRole,
        if (existingPublicId == null || existingPublicId.isEmpty)
          'publicId': publicId,
        if (!docExists) 'status': 'active',
        if (!docExists) 'profileCompleted': false,
        if (!docExists) 'profileCreatedAt': FieldValue.serverTimestamp(),
        if (!docExists) 'notificationsClearedAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
        if (!docExists) 'createdAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      return result;
    } catch (_) {
      _clearClaimsCache();
      rethrow;
    } finally {
      authTransitionInProgress.value = false;
    }
  }

  // Signs out of both Google Sign-In (if used) and Firebase Auth.
  Future<void> signOut() async {
    final uid = _auth.currentUser?.uid;
    if (uid != null && uid.isNotEmpty) {
      NotificationService.clearPopupTrackingForUser(uid);
    }
    _clearClaimsCache();
    final isGoogleUser =
        _auth.currentUser?.providerData.any(
          (provider) => provider.providerId == 'google.com',
        ) ??
        false;
    if (!Env.isLocalMode && isGoogleUser) {
      try {
        await _googleSignInClient.signOut();
      } catch (_) {
        // Always proceed with Firebase sign-out even if Play Services sign-out fails.
      }
    }
    await _auth.signOut();
  }

  /// Permanently deletes the signed-in user's Firestore profile, per-user notifications,
  /// and Firebase Auth login (within Spark-plan client capabilities).
  Future<void> deleteCurrentAccount() async {
    final user = _auth.currentUser;
    if (user == null) {
      throw StateError('No signed-in user to delete.');
    }
    final uid = user.uid;
    final userRef = _firestore.collection('users').doc(uid);
    final clockRef = _firestore.collection('_clock').doc(uid);

    // Snapshot profile first so we can restore it if Firebase Auth requires recent login.
    final existingSnap = await userRef.get();
    final backupData = existingSnap.data();

    NotificationService.clearPopupTrackingForUser(uid);
    await NotificationService().purgeUserNotifications(uid);

    if (existingSnap.exists) {
      await userRef.delete();
    }
    try {
      await clockRef.delete();
    } catch (_) {
      // Optional clock sync doc may not exist.
    }

    try {
      await user.delete();
    } on FirebaseAuthException catch (error) {
      if (backupData != null) {
        try {
          await userRef.set(backupData);
        } catch (_) {}
      }
      if (error.code == 'requires-recent-login') {
        throw StateError(
          'For security, please sign out and sign back in, then tap Delete My Account again.',
        );
      }
      rethrow;
    }

    _clearClaimsCache();
    final isGoogleUser = user.providerData.any(
      (provider) => provider.providerId == 'google.com',
    );
    if (!Env.isLocalMode && isGoogleUser) {
      try {
        await _googleSignInClient.signOut();
      } catch (_) {}
    }
  }

  Future<Map<String, dynamic>> _getClaims(User user) async {
    if (_cachedClaimsUid == user.uid && _cachedClaims != null) {
      return _cachedClaims!;
    }
    try {
      final token = await user.getIdTokenResult(false);
      final claims = token.claims ?? const <String, dynamic>{};
      _cachedClaimsUid = user.uid;
      _cachedClaims = claims;
      return claims;
    } catch (_) {
      if (_cachedClaimsUid == user.uid && _cachedClaims != null) {
        return _cachedClaims!;
      }
      return const <String, dynamic>{};
    }
  }

  // Reads the user's role from Firestore first, normalizing legacy vendor to staff.
  Future<String> getUserRole(User user) async {
    try {
      final doc = await _firestore.collection('users').doc(user.uid).get();
      final firestoreRole = doc.data()?['role'] as String?;
      if (firestoreRole != null && firestoreRole.isNotEmpty) {
        return firestoreRole == 'vendor' ? 'staff' : firestoreRole;
      }
    } catch (_) {
      // Fall back to cached claims if Firestore is temporarily unavailable.
    }
    final claims = await _getClaims(user);
    if (claims['role'] is String) {
      final claimRole = claims['role'] as String;
      return claimRole == 'vendor' ? 'staff' : claimRole;
    }
    if (claims['vendor'] == true || claims['staff'] == true) return 'staff';
    return 'renter';
  }

  Future<bool> hasVendorRole(User user) async {
    return (await getUserRole(user)) == 'staff';
  }

  Future<bool> hasAdminRole(User user) async {
    return (await getUserRole(user)) == 'admin';
  }
}
