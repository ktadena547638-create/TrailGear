// Streams gear reviews and saves renter ratings in a Firestore transaction.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

// Manages reading and writing gear reviews tied to completed bookings.
class GearReviewService {
  GearReviewService({FirebaseFirestore? firestore, FirebaseAuth? auth})
    : _firestore = firestore ?? FirebaseFirestore.instance,
      _auth = auth ?? FirebaseAuth.instance;

  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;

  // Streams all reviews for a gear item sorted newest first.
  Stream<List<Map<String, dynamic>>> watchGearReviews(String gearId) =>
      _firestore
          .collection('reviews')
          .where('gearId', isEqualTo: gearId)
          .snapshots()
          .map((snapshot) {
            final reviews =
                snapshot.docs.map((document) {
                  return <String, dynamic>{
                    'id': document.id,
                    ...document.data(),
                  };
                }).toList()..sort((left, right) {
                  final leftTime = left['updatedAt'];
                  final rightTime = right['updatedAt'];
                  final leftMillis = leftTime is Timestamp
                      ? leftTime.millisecondsSinceEpoch
                      : 0;
                  final rightMillis = rightTime is Timestamp
                      ? rightTime.millisecondsSinceEpoch
                      : 0;
                  return rightMillis.compareTo(leftMillis);
                });
            return reviews;
          })
          .distinct(listEquals);

  Future<Map<String, dynamic>?> getBookingReview(String bookingId) async {
    final snapshot = await _firestore
        .collection('reviews')
        .doc(bookingId)
        .get();
    return snapshot.data();
  }

  // Watches the review document for a single booking to show edit or add state.
  Stream<Map<String, dynamic>?> watchBookingReview(String bookingId) =>
      _firestore
          .collection('reviews')
          .doc(bookingId)
          .snapshots()
          .map((snapshot) => snapshot.data());

  // Saves or updates a review only if the signed-in renter owns the returned booking.
  Future<void> saveReview({
    required String bookingId,
    required int rating,
    required String text,
  }) async {
    final user = _auth.currentUser;
    if (user == null) {
      throw StateError('Sign in before submitting a review.');
    }
    if (rating < 1 || rating > 5) {
      throw ArgumentError('Rating must be between 1 and 5.');
    }
    final trimmedText = text.trim();
    if (trimmedText.length > 1000) {
      throw ArgumentError('Review text must be 1000 characters or fewer.');
    }

    final bookingRef = _firestore.collection('bookings').doc(bookingId);
    final reviewRef = _firestore.collection('reviews').doc(bookingId);

    await _firestore.runTransaction((transaction) async {
      final bookingSnap = await transaction.get(bookingRef);
      if (!bookingSnap.exists) {
        throw StateError('This booking no longer exists.');
      }
      final bookingData = bookingSnap.data()!;
      if (bookingData['renterUid'] != user.uid) {
        throw StateError('You can only review your own bookings.');
      }
      if (bookingData['status'] != 'returned') {
        throw StateError('You can review gear after it has been returned.');
      }
      final gearId = bookingData['gearId'] as String? ?? '';
      if (gearId.isEmpty) {
        throw StateError('Booking is missing gear information.');
      }

      final gearRef = _firestore.collection('gear').doc(gearId);
      final gearSnap = await transaction.get(gearRef);
      if (!gearSnap.exists) {
        throw StateError('The gear listing no longer exists.');
      }
      final existingReviewSnap = await transaction.get(reviewRef);

      final gearData = gearSnap.data()!;
      var reviewCount = (gearData['reviewCount'] as num?)?.toInt() ?? 0;
      var ratingTotal = (gearData['ratingTotal'] as num?)?.toDouble() ?? 0;

      // Replace the old score when editing an existing review instead of double-counting.
      if (existingReviewSnap.exists) {
        final previousRating =
            (existingReviewSnap.data()?['rating'] as num?)?.toDouble() ?? 0;
        ratingTotal = ratingTotal - previousRating + rating;
      } else {
        reviewCount += 1;
        ratingTotal += rating;
      }

      final reviewerName =
          (bookingData['renterName'] as String?)?.trim().isNotEmpty == true
          ? (bookingData['renterName'] as String).trim()
          : (user.displayName?.trim().isNotEmpty == true
                ? user.displayName!.trim()
                : 'TrailGear renter');
      final safeRatingTotal = ratingTotal < 0 ? 0.0 : ratingTotal;
      final ratingAvg = reviewCount > 0 ? safeRatingTotal / reviewCount : 0.0;

      transaction.set(reviewRef, {
        'bookingId': bookingId,
        'gearId': gearId,
        'renterUid': user.uid,
        'renterId': user.uid,
        'userId': user.uid,
        'renterName': reviewerName,
        'reviewerName': reviewerName,
        'rating': rating,
        'text': trimmedText,
        'comment': trimmedText,
        'updatedAt': FieldValue.serverTimestamp(),
        if (!existingReviewSnap.exists)
          'createdAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      // Keep aggregated review count and average rating synced on the gear document.
      transaction.update(gearRef, {
        'reviewCount': reviewCount,
        'ratingTotal': safeRatingTotal,
        'ratingAvg': ratingAvg,
        'rating': ratingAvg,
        'updatedAt': FieldValue.serverTimestamp(),
      });

      transaction.update(bookingRef, {
        'reviewed': true,
        'rating': rating,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }
}
