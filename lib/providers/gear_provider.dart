import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/gear_item.dart';
import 'gear_service_provider.dart';

final gearProvider = StreamProvider<List<GearItem>>(
  (ref) => ref.read(gearServiceProvider).watchGear(),
);
