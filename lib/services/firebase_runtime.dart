import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import '../config/env.dart';

class FirebaseRuntime {
  static Future<void> initialize() async {
    if (Env.useFirebaseEmulators) {
      if (Env.firebaseProjectId != 'demo-trailgear') {
        throw StateError(
          'Firebase emulators require FIREBASE_PROJECT_ID=demo-trailgear.',
        );
      }
      await Firebase.initializeApp(
        options: FirebaseOptions(
          apiKey: Env.firebaseApiKey.isEmpty
              ? 'demo-api-key'
              : Env.firebaseApiKey,
          appId: Env.firebaseAppId.isEmpty
              ? '1:1234567890:android:demo'
              : Env.firebaseAppId,
          messagingSenderId: Env.firebaseMessagingSenderId.isEmpty
              ? '1234567890'
              : Env.firebaseMessagingSenderId,
          projectId: 'demo-trailgear',
          authDomain: Env.firebaseAuthDomain.isEmpty
              ? 'demo-trailgear.firebaseapp.com'
              : Env.firebaseAuthDomain,
          storageBucket: Env.firebaseStorageBucket.isEmpty
              ? 'demo-trailgear.appspot.com'
              : Env.firebaseStorageBucket,
        ),
      );
    } else if (kIsWeb) {
      if (Env.firebaseApiKey.isEmpty ||
          Env.firebaseAppId.isEmpty ||
          Env.firebaseMessagingSenderId.isEmpty ||
          Env.firebaseProjectId.isEmpty ||
          Env.firebaseAuthDomain.isEmpty ||
          Env.firebaseStorageBucket.isEmpty) {
        throw StateError(
          'Web Firebase settings are missing. Provide Firebase --dart-define values.',
        );
      }
      await Firebase.initializeApp(
        options: FirebaseOptions(
          apiKey: Env.firebaseApiKey,
          appId: Env.firebaseAppId,
          messagingSenderId: Env.firebaseMessagingSenderId,
          projectId: Env.firebaseProjectId,
          authDomain: Env.firebaseAuthDomain,
          storageBucket: Env.firebaseStorageBucket,
        ),
      );
    } else {
      await Firebase.initializeApp();
    }

    if (Env.useFirebaseEmulators) {
      FirebaseAuth.instance.useAuthEmulator(
        Env.firebaseEmulatorHost,
        Env.authEmulatorPort,
      );
      FirebaseFirestore.instance.useFirestoreEmulator(
        Env.firebaseEmulatorHost,
        Env.firestoreEmulatorPort,
      );
    }

    FirebaseFirestore.instance.settings = const Settings(
      persistenceEnabled: true,
    );
  }
}
