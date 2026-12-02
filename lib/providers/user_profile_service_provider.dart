import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/user_profile_service.dart';

final userProfileServiceProvider = Provider<UserProfileService>(
  (ref) => UserProfileService(),
);
