// Provides the shared HubService instance for reading and updating hubs.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/hub_service.dart';

// Exposes HubService to Riverpod consumers.
final hubServiceProvider = Provider<HubService>((ref) => HubService());
