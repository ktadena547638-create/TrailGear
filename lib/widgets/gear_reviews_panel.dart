// Streams and displays customer star ratings and written reviews for a gear item.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/gear_review_service_provider.dart';
import '../theme/app_colors.dart';
import '../utils/date_format.dart';

/// Opens a dedicated Customer Reviews bottom sheet for a gear item.
Future<void> showCustomerReviewsSheet(
  BuildContext context, {
  required String gearId,
  required String gearName,
  required double averageRating,
  required int reviewCount,
}) {
  final ratingSummary = reviewCount == 0
      ? 'No reviews yet'
      : '★ ${averageRating.toStringAsFixed(1)} • $reviewCount ${reviewCount == 1 ? 'review' : 'reviews'}';
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: kPureWhite,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (sheetContext) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.65,
      minChildSize: 0.45,
      maxChildSize: 0.9,
      builder: (_, scrollController) => SafeArea(
        top: false,
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: kStoneBorder,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
              child: Row(
                children: [
                  const Icon(Icons.star_rounded, color: kWarningAmber, size: 22),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Customer Reviews',
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                            color: kTrailCharcoal,
                          ),
                        ),
                        Text(
                          '$gearName · $ratingSummary',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: kSlateMoss,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: kStoneBorder),
            Expanded(
              child: SingleChildScrollView(
                controller: scrollController,
                padding: const EdgeInsets.all(16),
                child: GearReviewsPanel(gearId: gearId),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Clickable Customer Reviews summary card that opens the dedicated reviews sheet.
class CustomerReviewsCard extends StatelessWidget {
  const CustomerReviewsCard({
    required this.gearId,
    required this.gearName,
    required this.averageRating,
    required this.reviewCount,
    super.key,
  });

  final String gearId;
  final String gearName;
  final double averageRating;
  final int reviewCount;

  @override
  Widget build(BuildContext context) {
    final summary = reviewCount == 0
        ? 'No reviews yet'
        : '★ ${averageRating.toStringAsFixed(1)} • $reviewCount ${reviewCount == 1 ? 'review' : 'reviews'}';
    return InkWell(
      onTap: () => showCustomerReviewsSheet(
        context,
        gearId: gearId,
        gearName: gearName,
        averageRating: averageRating,
        reviewCount: reviewCount,
      ),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: kLightGreen,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: kStoneBorder),
        ),
        child: Row(
          children: [
            const Icon(Icons.star_rounded, color: kWarningAmber, size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Customer Reviews',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                      color: kTrailCharcoal,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    summary,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: kPineGreen,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right, color: kPineGreen),
          ],
        ),
      ),
    );
  }
}

// Renders the live list of renter reviews under a gear listing.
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
                      for (var i = 0; i < 5; i++)
                        Icon(
                          i < rating
                              ? Icons.star_rounded
                              : Icons.star_outline_rounded,
                          color: kWarningAmber,
                          size: 16,
                        ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          reviewer,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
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
