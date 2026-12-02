import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/hub_service.dart';

final hubServiceProvider = Provider<HubService>((ref) => HubService());
