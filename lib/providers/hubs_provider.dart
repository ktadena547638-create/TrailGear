// Streams the list of all TrailGear pickup hubs from Firestore.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/hub.dart';
import 'hub_service_provider.dart';

// Watches hubs in real time for maps, filters, and admin management.
final hubsProvider = StreamProvider<List<Hub>>(
  (ref) => ref.read(hubServiceProvider).watchHubs(),
);
