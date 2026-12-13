// Provides the shared AdminService instance for admin actions.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/admin_service.dart';

// Exposes AdminService to Riverpod consumers.
final adminServiceProvider = Provider<AdminService>((ref) => AdminService());
