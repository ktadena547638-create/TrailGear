import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'auth_state_provider.dart';
import 'user_profile_service_provider.dart';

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
