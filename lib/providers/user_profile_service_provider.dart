// Provides the shared UserProfileService instance for profile reads and updates.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/user_profile_service.dart';

// Exposes UserProfileService to Riverpod consumers.
final userProfileServiceProvider = Provider<UserProfileService>(
  (ref) => UserProfileService(),
);
