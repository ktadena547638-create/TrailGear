import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/gear_review_service.dart';

final gearReviewServiceProvider = Provider<GearReviewService>(
  (ref) => GearReviewService(),
);
