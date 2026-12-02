import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/hub.dart';
import 'hub_service_provider.dart';

final hubsProvider = StreamProvider<List<Hub>>(
  (ref) => ref.read(hubServiceProvider).watchHubs(),
);
