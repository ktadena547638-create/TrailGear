import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/gear_review_service_provider.dart';
import '../theme/app_colors.dart';

class GearReviewsPanel extends ConsumerWidget {
  const GearReviewsPanel({required this.gearId, super.key});

  final String gearId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reviews = ref
        .watch(gearReviewServiceProvider)
        .watchGearReviews(gearId);
    return StreamBuilder<List<Map<String, dynamic>>>(
      stream: reviews,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Text(
            'Customer reviews could not be loaded.',
            style: TextStyle(color: kSlateMoss),
          );
        }
        if (!snapshot.hasData) {
          return const Padding(
            padding: EdgeInsets.all(8),
            child: LinearProgressIndicator(),
          );
        }
        if (snapshot.data!.isEmpty) {
          return const Text(
            'No customer reviews yet.',
            style: TextStyle(color: kSlateMoss),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: snapshot.data!.map((review) {
            final rating = (review['rating'] as num?)?.toInt() ?? 0;
            return Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${'★' * rating}${'☆' * (5 - rating)} · ${review['renterName'] ?? 'Renter'}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  Text(review['text'] as String? ?? ''),
                ],
              ),
            );
          }).toList(),
        );
      },
    );
  }
}
