// Handles email and Google sign-in, registration, sign-out, and user role lookup.
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:google_sign_in/google_sign_in.dart';

import '../config/env.dart';
import 'cloudinary_selfie_service.dart';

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

  // Signs in with email and password, blocking deleted or blacklisted accounts.
  Future<UserCredential> signIn(String email, String password) async {
    _clearClaimsCache();
    final credential = await _auth.signInWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
    final user = credential.user;
    if (user != null) {
      final userRef = _firestore.collection('users').doc(user.uid);
      final existing = await userRef.get();
      if (!existing.exists) {
        await _auth.signOut();
        throw StateError(
          'This account has been removed by an administrator.',
        );
      }
      final existingData = existing.data() ?? const <String, dynamic>{};
      if (existingData['isDeleted'] == true) {
        await _auth.signOut();
        throw StateError(
          'This account has been removed by an administrator.',
        );
      }
      if (existingData['isBlacklisted'] == true ||
          existingData['status'] == 'blacklisted') {
        await _auth.signOut();
        throw StateError(
          'This account has been suspended by an administrator.',
        );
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
        final publicId = (existingPublicId == null || existingPublicId.isEmpty)
            ? await _generateUniquePublicId()
            : existingPublicId;
        await userRef.set({
          'uid': user.uid,
          'email': user.email,
          if ((existingData['displayName'] as String?)?.isNotEmpty != true)
            'displayName': user.displayName ?? 'TrailGear user',
          'role': initialRole,
          'publicId': publicId,
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      }
    }
    return credential;
  }

  // Creates a Firebase Auth account, uploads the selfie, and saves the Firestore user profile.
  Future<UserCredential> register({
    required String email,
    required String password,
    required String displayName,
    required String username,
    String phone = '',
    String bio = '',
    XFile? selfie,
  }) async {
    final credential = await _auth.createUserWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
    final user = credential.user!;
    try {
      await user.updateDisplayName(displayName.trim());
      final uploadedSelfie = selfie == null
          ? null
          : await _selfies.uploadSelfie(user.uid, selfie);
      final initialRole = await _resolveInitialRole();
      final publicId = await _generateUniquePublicId();
      await _firestore.collection('users').doc(user.uid).set({
        'uid': user.uid,
        'email': user.email,
        'displayName': displayName.trim(),
        'username': username.trim().replaceFirst(RegExp(r'^@+'), ''),
        if (phone.trim().isNotEmpty) 'phone': phone.trim(),
        if (bio.trim().isNotEmpty) 'bio': bio.trim(),
        if (uploadedSelfie != null) 'selfieUrl': uploadedSelfie.url,
        'role': initialRole,
        'publicId': publicId,
        'status': 'active',
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      await user.getIdToken(true);
      _clearClaimsCache();
      return credential;
    } catch (error) {
      // Roll back partial profile or auth account if any registration step fails.
      final cleanupErrors = <Object>[];
      try {
        await _firestore.collection('users').doc(user.uid).delete();
      } catch (cleanupError) {
        cleanupErrors.add(cleanupError);
      }
      try {
        await user.delete();
      } catch (cleanupError) {
        cleanupErrors.add(cleanupError);
      }
      if (cleanupErrors.isNotEmpty) {
        throw StateError(
          'Registration failed: $error. Account cleanup also failed: ${cleanupErrors.join('; ')}',
        );
      }
      rethrow;
    }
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
      final existing = await userRef.get();
      final existingData = existing.data() ?? const <String, dynamic>{};
      if (existing.exists && existingData['isDeleted'] == true) {
        await signOut();
        throw StateError('This account has been removed by an administrator.');
      }
      if (existing.exists &&
          (existingData['isBlacklisted'] == true ||
              existingData['status'] == 'blacklisted')) {
        await signOut();
        throw StateError('This account has been suspended by an administrator.');
      }
      final rawExistingRole = existingData['role'] as String?;
      final hasExistingRole =
          existing.exists && rawExistingRole?.isNotEmpty == true;
      // Only check for first-ever admin on brand-new user creation; existing docs
      // without a role must default to 'renter' to satisfy Firestore update rules.
      final initialRole = hasExistingRole
          ? (rawExistingRole == 'vendor' ? 'staff' : rawExistingRole!)
          : (existing.exists ? 'renter' : await _resolveInitialRole());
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
        if (!existing.exists) 'status': 'active',
        'updatedAt': FieldValue.serverTimestamp(),
        if (!existing.exists) 'createdAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      return result;
    } catch (_) {
      _clearClaimsCache();
      rethrow;
    }
  }

  // Signs out of both Google Sign-In (if used) and Firebase Auth.
  Future<void> signOut() async {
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
