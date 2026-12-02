import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/gear_service.dart';

final gearServiceProvider = Provider<GearService>((ref) => GearService());
