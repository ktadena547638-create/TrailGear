// Provides the shared GearReviewService instance for reading and submitting reviews.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/gear_review_service.dart';

// Exposes GearReviewService to Riverpod consumers.
final gearReviewServiceProvider = Provider<GearReviewService>(
  (ref) => GearReviewService(),
);
