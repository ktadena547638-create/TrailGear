// Provides the shared AuthService instance for sign-in and account actions.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/auth_service.dart';

// Exposes AuthService to Riverpod consumers.
final authServiceProvider = Provider<AuthService>((ref) => AuthService());
