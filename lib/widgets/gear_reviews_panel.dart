import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/gear_review_service_provider.dart';
import '../theme/app_colors.dart';
import '../utils/date_format.dart';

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
            final rating = ((review['rating'] as num?)?.toInt() ?? 0).clamp(
              0,
              5,
            );
            final reviewer =
                (review['reviewerName'] as String?)?.trim().isNotEmpty == true
                ? (review['reviewerName'] as String).trim()
                : ((review['renterName'] as String?)?.trim().isNotEmpty == true
                      ? (review['renterName'] as String).trim()
                      : 'Renter');
            final comment =
                (review['comment'] as String?)?.trim().isNotEmpty == true
                ? (review['comment'] as String).trim()
                : (review['text'] as String? ?? '').trim();
            final ts = review['createdAt'] ?? review['updatedAt'];
            final dateLabel = ts is Timestamp
                ? formatReadableDate(ts.toDate())
                : '';
            return Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${'★' * rating}${'☆' * (5 - rating)} · $reviewer',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                      if (dateLabel.isNotEmpty)
                        Text(
                          dateLabel,
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: kSlateMoss,
                          ),
                        ),
                    ],
                  ),
                  if (comment.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(comment),
                  ],
                ],
              ),
            );
          }).toList(),
        );
      },
    );
  }
}
