// Provides the shared GearService instance for gear catalog operations.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/gear_service.dart';

// Exposes GearService to Riverpod consumers.
final gearServiceProvider = Provider<GearService>((ref) => GearService());
