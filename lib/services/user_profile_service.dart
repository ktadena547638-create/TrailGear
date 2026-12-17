// Reads and updates the signed-in user's profile details and selfie in Firestore.
import 'package:camera/camera.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'cloudinary_selfie_service.dart';

// Manages user profile streams, name/username edits, and selfie updates.
class UserProfileService {
  UserProfileService({
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
    CloudinarySelfieService? selfies,
  }) : _firestore = firestore ?? FirebaseFirestore.instance,
       _auth = auth ?? FirebaseAuth.instance,
       _selfies = selfies ?? CloudinarySelfieService(auth: auth);

  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;
  final CloudinarySelfieService _selfies;

  Stream<Map<String, dynamic>> watchCurrentProfile() {
    final user = _auth.currentUser;
    if (user == null) return Stream.value(const {});
    return watchProfile(user.uid);
  }

  // Streams a user's Firestore document so role and profile changes update live.
  Stream<Map<String, dynamic>> watchProfile(String uid) => _firestore
      .collection('users')
      .doc(uid)
      .snapshots()
      .map((snapshot) => snapshot.data() ?? const {});

  // Updates display name, username, phone, and bio in Firebase Auth and Firestore.
  Future<void> updateProfile({
    required String displayName,
    required String username,
    String phone = '',
    String bio = '',
  }) async {
    final user = _auth.currentUser;
    if (user == null) {
      throw StateError('Sign in to update your profile.');
    }
    final cleanName = displayName.trim();
    final cleanUsername = username.trim().replaceFirst(RegExp(r'^@+'), '');
    if (cleanName.isEmpty) {
      throw ArgumentError('Full name cannot be empty.');
    }
    if (cleanUsername.isEmpty) {
      throw ArgumentError('Username cannot be empty.');
    }

    await user.updateDisplayName(cleanName);
    final cleanPhone = phone.trim();
    final cleanBio = bio.trim();

    final docRef = _firestore.collection('users').doc(user.uid);
    final existing = await docRef.get();
    if (!existing.exists) {
      await docRef.set({
        'uid': user.uid,
        'email': user.email,
        'displayName': cleanName,
        'username': cleanUsername,
        if (cleanPhone.isNotEmpty) 'phone': cleanPhone,
        if (cleanBio.isNotEmpty) 'bio': cleanBio,
        'role': 'renter',
        'status': 'active',
        'profileCompleted': true,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      return;
    }

    await docRef.set({
      'uid': user.uid,
      'email': user.email,
      'displayName': cleanName,
      'username': cleanUsername,
      'phone': cleanPhone.isEmpty ? FieldValue.delete() : cleanPhone,
      'bio': cleanBio.isEmpty ? FieldValue.delete() : cleanBio,
      'profileCompleted': true,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  // Compresses a new selfie and stores its data URI on the user's profile.
  Future<void> updatePhoto(XFile selfie) async {
    final user = _auth.currentUser;
    if (user == null) {
      throw StateError('Sign in to update your profile photo.');
    }
    final uploaded = await _selfies.uploadSelfie(user.uid, selfie);
    await _firestore.collection('users').doc(user.uid).set({
      'uid': user.uid,
      'selfieUrl': uploaded.url,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  // Clears the user's stored selfie URL in Firestore and Firebase Auth.
  Future<void> deletePhoto() async {
    final user = _auth.currentUser;
    if (user == null) {
      throw StateError('Sign in to remove your profile photo.');
    }
    if (user.photoURL != null) {
      await user.updatePhotoURL(null);
    }
    await _firestore.collection('users').doc(user.uid).set({
      'uid': user.uid,
      'selfieUrl': '',
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }
}
