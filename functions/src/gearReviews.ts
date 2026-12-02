import { getApps, initializeApp } from 'firebase-admin/app';
import { FieldValue, getFirestore } from 'firebase-admin/firestore';
import { HttpsError, onCall } from 'firebase-functions/v2/https';

if (getApps().length === 0) initializeApp();
const db = getFirestore();

export const submitGearReview = onCall(async (request) => {
  if (!request.auth) {
    throw new HttpsError('unauthenticated', 'Sign in is required.');
  }
  if (
    request.auth.token.role === 'vendor' ||
    request.auth.token.role === 'admin'
  ) {
    throw new HttpsError('permission-denied', 'Only renters can leave reviews.');
  }
  const { bookingId, rating, text } = request.data ?? {};
  if (
    typeof bookingId !== 'string' ||
    bookingId.length === 0 ||
    typeof rating !== 'number' ||
    !Number.isInteger(rating) ||
    rating < 1 ||
    rating > 5 ||
    typeof text !== 'string' ||
    text.trim().length < 1 ||
    text.trim().length > 1000
  ) {
    throw new HttpsError(
      'invalid-argument',
      'Choose a star rating and enter a review of 1 to 1000 characters.',
    );
  }

  const bookingRef = db.collection('bookings').doc(bookingId);
  const reviewRef = db.collection('reviews').doc(bookingId);
  let created = false;
  await db.runTransaction(async (transaction) => {
    const bookingSnapshot = await transaction.get(bookingRef);
    if (!bookingSnapshot.exists) {
      throw new HttpsError('not-found', 'The booking does not exist.');
    }
    const booking = bookingSnapshot.data()!;
    if (booking.renterUid !== request.auth!.uid) {
      throw new HttpsError(
        'permission-denied',
        'Only the renter who made this booking can review it.',
      );
    }
    if (booking.status !== 'returned') {
      throw new HttpsError(
        'failed-precondition',
        'Reviews can be submitted after the rental has been returned.',
      );
    }
    const gearRef = db.collection('gear').doc(booking.gearId as string);
    const [gearSnapshot, reviewSnapshot] = await Promise.all([
      transaction.get(gearRef),
      transaction.get(reviewRef),
    ]);
    if (!gearSnapshot.exists) {
      throw new HttpsError('not-found', 'The gear listing no longer exists.');
    }
    const existing = reviewSnapshot.data();
    if (existing && existing.renterUid !== request.auth!.uid) {
      throw new HttpsError(
        'permission-denied',
        'This booking already has a review from its renter.',
      );
    }
    const gear = gearSnapshot.data()!;
    const oldRating = existing ? Number(existing.rating) || 0 : 0;
    const reviewCount = Number(gear.reviewCount) || 0;
    const ratingTotal = Number(gear.ratingTotal) || 0;
    created = !existing;
    transaction.set(
      reviewRef,
      {
        bookingId,
        gearId: booking.gearId,
        renterUid: request.auth!.uid,
        renterName: booking.renterName ?? 'Renter',
        rating,
        text: text.trim(),
        ...(existing?.createdAt ? {} : { createdAt: FieldValue.serverTimestamp() }),
        updatedAt: FieldValue.serverTimestamp(),
      },
      { merge: false },
    );
    transaction.update(gearRef, {
      reviewCount: reviewCount + (created ? 1 : 0),
      ratingTotal: ratingTotal - oldRating + rating,
      updatedAt: FieldValue.serverTimestamp(),
    });
  });
  return { saved: true, created };
});
