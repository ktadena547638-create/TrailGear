import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:camera/camera.dart';

import '../config/env.dart';
import 'cloudinary_selfie_service.dart';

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

  GoogleSignIn get _googleSignInClient =>
      _googleSignIn ??= GoogleSignIn();

  Stream<User?> get authChanges => _auth.authStateChanges();

  void _clearClaimsCache() {
    _cachedClaimsUid = null;
    _cachedClaims = null;
  }

  Future<UserCredential> signIn(String email, String password) async {
    _clearClaimsCache();
    return _auth.signInWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
  }

  Future<UserCredential> register({
    required String email,
    required String password,
    required String displayName,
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
      await _firestore.collection('users').doc(user.uid).set({
        'uid': user.uid,
        'email': user.email,
        'displayName': displayName.trim(),
        if (uploadedSelfie != null) 'selfieUrl': uploadedSelfie.url,
        'role': 'renter',
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      await user.getIdToken(true);
      _clearClaimsCache();
      return credential;
    } catch (error) {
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

  Future<UserCredential> signInWithGoogle() async {
    if (Env.isLocalMode) {
      throw StateError('Google sign-in is disabled in the local demo.');
    }
    final account = await _googleSignInClient.signIn();
    if (account == null) {
      throw StateError('Google sign-in was cancelled.');
    }
    final tokens = await account.authentication;
    final credential = GoogleAuthProvider.credential(
      accessToken: tokens.accessToken,
      idToken: tokens.idToken,
    );
    final result = await _auth.signInWithCredential(credential);
    _clearClaimsCache();
    final user = result.user!;
    final userRef = _firestore.collection('users').doc(user.uid);
    final existing = await userRef.get();
    final hasExistingRole =
        existing.exists &&
        (existing.data()?['role'] as String?)?.isNotEmpty == true;
    await userRef.set({
      'uid': user.uid,
      'email': user.email,
      'displayName': user.displayName ?? 'TrailGear renter',
      'selfieUrl': user.photoURL,
      if (!hasExistingRole) 'role': 'renter',
      'updatedAt': FieldValue.serverTimestamp(),
      if (!existing.exists) 'createdAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    return result;
  }

  Future<void> signOut() async {
    _clearClaimsCache();
    final isGoogleUser =
        _auth.currentUser?.providerData.any(
          (provider) => provider.providerId == 'google.com',
        ) ??
        false;
    if (!Env.isLocalMode && isGoogleUser) {
      await _googleSignInClient.signOut();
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

  Future<String> getUserRole(User user) async {
    try {
      final doc = await _firestore.collection('users').doc(user.uid).get();
      final firestoreRole = doc.data()?['role'] as String?;
      if (firestoreRole != null && firestoreRole.isNotEmpty) {
        return firestoreRole;
      }
    } catch (_) {
      // Fall back to cached claims if Firestore is temporarily unavailable.
    }
    final claims = await _getClaims(user);
    if (claims['role'] is String) return claims['role'] as String;
    if (claims['vendor'] == true) return 'vendor';
    return 'renter';
  }

  Future<bool> hasVendorRole(User user) async {
    return (await getUserRole(user)) == 'vendor';
  }

  Future<bool> hasAdminRole(User user) async {
    return (await getUserRole(user)) == 'admin';
  }
}
