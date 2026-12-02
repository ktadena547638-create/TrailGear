import { getApps, initializeApp } from 'firebase-admin/app';
import { FieldValue, getFirestore } from 'firebase-admin/firestore';
import { HttpsError, onCall } from 'firebase-functions/v2/https';
import { removeBookingSlot, updateBookingSlotStatus } from './bookingAvailability';
import { transitionBookingStatus } from './bookingLifecycle';
import { paymentReceipt } from './receipts';

if (getApps().length === 0) initializeApp();
const db = getFirestore();

async function simulateCartPayment(
  checkoutId: string,
  renterUid: string,
  succeeds: boolean,
) {
  const checkoutRef = db.collection('checkouts').doc(checkoutId);
  let bookingIds: string[] = [];
  await db.runTransaction(async (transaction) => {
    const checkoutSnapshot = await transaction.get(checkoutRef);
    if (!checkoutSnapshot.exists) {
      throw new HttpsError('not-found', 'The cart checkout does not exist.');
    }
    const checkout = checkoutSnapshot.data()!;
    if (checkout.renterUid !== renterUid) {
      throw new HttpsError(
        'permission-denied',
        'This cart checkout belongs to another renter.',
      );
    }
    if (
      !Array.isArray(checkout.bookingIds) ||
      checkout.bookingIds.length < 1 ||
      checkout.bookingIds.length > 20 ||
      checkout.bookingIds.some((id: unknown) => typeof id !== 'string') ||
      new Set(checkout.bookingIds).size !== checkout.bookingIds.length
    ) {
      throw new HttpsError(
        'failed-precondition',
        'The cart checkout contains invalid bookings.',
      );
    }
    if (checkout.status === (succeeds ? 'paid' : 'payment_failed')) {
      bookingIds = checkout.bookingIds;
      return;
    }
    if (checkout.status !== 'pending') {
      throw new HttpsError(
        'failed-precondition',
        'This cart checkout is no longer awaiting payment.',
      );
    }
    bookingIds = checkout.bookingIds;
    const bookingRefs = bookingIds.map((id) =>
      db.collection('bookings').doc(id),
    );
    const bookingSnapshots = await Promise.all(
      bookingRefs.map((reference) => transaction.get(reference)),
    );
    const bookings = bookingSnapshots.map((snapshot) => {
      if (!snapshot.exists) {
        throw new HttpsError(
          'not-found',
          'A cart booking no longer exists.',
        );
      }
      const booking = snapshot.data()!;
      if (
        booking.renterUid !== renterUid ||
        booking.checkoutId !== checkoutId ||
        booking.status !== 'pending' ||
        typeof booking.gearId !== 'string'
      ) {
        throw new HttpsError(
          'failed-precondition',
          'A cart booking is not ready for payment.',
        );
      }
      return booking;
    });
    const gearRefs = bookings.map((booking) =>
      db.collection('gear').doc(booking.gearId as string),
    );
    const gearSnapshots = await Promise.all(
      gearRefs.map((reference) => transaction.get(reference)),
    );
    if (gearSnapshots.some((snapshot) => !snapshot.exists)) {
      throw new HttpsError('not-found', 'A cart item no longer exists.');
    }

    for (let index = 0; index < bookings.length; index += 1) {
      const booking = bookings[index];
      const bookingRef = bookingRefs[index];
      const gearRef = gearRefs[index];
      const gear = gearSnapshots[index].data()!;
      const nextStatus = transitionBookingStatus(
        booking.status,
        succeeds ? 'paid' : 'payment_failed',
      );
      if (succeeds) {
        transaction.update(bookingRef, {
          status: nextStatus,
          paymentIntentId: `demo-payment-${checkoutId}`,
          paidAt: FieldValue.serverTimestamp(),
          updatedAt: FieldValue.serverTimestamp(),
        });
        transaction.update(gearRef, {
          occupiedSlots: updateBookingSlotStatus(
            gear.occupiedSlots,
            bookingRef.id,
            'paid',
          ),
          updatedAt: FieldValue.serverTimestamp(),
        });
        transaction.create(
          db.collection('test_inbox').doc(`${bookingRef.id}_paid`),
          paymentReceipt(bookingRef.id, booking),
        );
      } else {
        transaction.update(bookingRef, {
          status: nextStatus,
          paymentFailedAt: FieldValue.serverTimestamp(),
          updatedAt: FieldValue.serverTimestamp(),
        });
        transaction.update(gearRef, {
          occupiedSlots: removeBookingSlot(gear.occupiedSlots, bookingRef.id),
          updatedAt: FieldValue.serverTimestamp(),
        });
      }
    }
    transaction.update(checkoutRef, {
      status: succeeds ? 'paid' : 'payment_failed',
      ...(succeeds ? { paymentIntentId: `demo-payment-${checkoutId}` } : {}),
      updatedAt: FieldValue.serverTimestamp(),
    });
  });
  return {
    status: succeeds ? 'paid' : 'payment_failed',
    checkoutId,
    bookingIds,
  };
}

export const simulateEmulatorPayment = onCall(async (request) => {
  if (
    process.env.FUNCTIONS_EMULATOR !== 'true' ||
    process.env.GCLOUD_PROJECT !== 'demo-trailgear'
  ) {
    throw new HttpsError(
      'failed-precondition',
      'Simulated payment is only available in the demo Firebase emulators.',
    );
  }
  if (!request.auth) {
    throw new HttpsError('unauthenticated', 'Sign in is required.');
  }
  if (
    request.auth.token.role === 'vendor' ||
    request.auth.token.role === 'admin'
  ) {
    throw new HttpsError(
      'permission-denied',
      'Vendor and admin accounts cannot pay for gear.',
    );
  }
  const bookingId = request.data?.bookingId;
  const succeeds = request.data?.succeeds ?? true;
  if (typeof succeeds !== 'boolean') {
    throw new HttpsError('invalid-argument', 'A payment outcome is required.');
  }
  const checkoutId = request.data?.checkoutId;
  if (checkoutId !== undefined) {
    if (typeof checkoutId !== 'string' || checkoutId.length === 0) {
      throw new HttpsError('invalid-argument', 'A checkout ID is required.');
    }
    return simulateCartPayment(checkoutId, request.auth.uid, succeeds);
  }
  if (typeof bookingId !== 'string' || bookingId.length === 0) {
    throw new HttpsError(
      'invalid-argument',
      'A booking or checkout ID is required.',
    );
  }

  const bookingRef = db.collection('bookings').doc(bookingId);
  const receiptRef = db.collection('test_inbox').doc(`${bookingId}_paid`);
  const paymentIntentId = `demo-payment-${bookingId}`;
  await db.runTransaction(async (transaction) => {
    const bookingSnapshot = await transaction.get(bookingRef);
    if (!bookingSnapshot.exists) {
      throw new HttpsError('not-found', 'The booking does not exist.');
    }
    const booking = bookingSnapshot.data()!;
    if (booking.renterUid !== request.auth!.uid) {
      throw new HttpsError('permission-denied', 'This booking belongs to another renter.');
    }
    if (booking.status === 'payment_failed' && !succeeds) return;
    const nextStatus = transitionBookingStatus(
      booking.status,
      succeeds ? 'paid' : 'payment_failed',
    );
    if (nextStatus === booking.status) return;

    const gearRef = db.collection('gear').doc(booking.gearId as string);
    const gearSnapshot = await transaction.get(gearRef);
    if (!gearSnapshot.exists) {
      throw new HttpsError('not-found', 'The listed gear no longer exists.');
    }
    if (!succeeds) {
      transaction.update(bookingRef, {
        status: nextStatus,
        paymentFailedAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      });
      transaction.update(gearRef, {
        occupiedSlots: removeBookingSlot(
          gearSnapshot.data()!.occupiedSlots,
          bookingId,
        ),
        updatedAt: FieldValue.serverTimestamp(),
      });
      return;
    }

    transaction.update(bookingRef, {
      status: nextStatus,
      paymentIntentId,
      paidAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });
    transaction.update(gearRef, {
      occupiedSlots: updateBookingSlotStatus(
        gearSnapshot.data()!.occupiedSlots,
        bookingId,
        'paid',
      ),
      updatedAt: FieldValue.serverTimestamp(),
    });
    transaction.create(receiptRef, paymentReceipt(bookingId, booking));
  });

  return succeeds
    ? { status: 'paid', paymentIntentId }
    : { status: 'payment_failed' };
});
