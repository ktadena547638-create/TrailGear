// Streams the signed-in user's Firestore profile document in real time.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'auth_state_provider.dart';
import 'user_profile_service_provider.dart';

// Watches the active user's profile fields (role, username, selfie, and hub assignment).
final userProfileProvider = StreamProvider<Map<String, dynamic>>((ref) {
  final auth = ref.watch(authStateProvider);
  return auth.when(
    data: (user) => user == null
        ? Stream.value(const {})
        : ref.read(userProfileServiceProvider).watchProfile(user.uid),
    loading: () => Stream.value(const {}),
    error: (error, stackTrace) => Stream.error(error, stackTrace),
  );
});
