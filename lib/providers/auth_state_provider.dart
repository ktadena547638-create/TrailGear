// Streams the currently signed-in Firebase user for auth and routing guards.
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Emits a User whenever sign-in or sign-out occurs, or null when signed out.
final authStateProvider = StreamProvider<User?>(
  (ref) => FirebaseAuth.instance.authStateChanges(),
);
