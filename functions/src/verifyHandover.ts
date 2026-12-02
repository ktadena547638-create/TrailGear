import { getApps, initializeApp } from 'firebase-admin/app';
import { FieldValue, getFirestore, Timestamp } from 'firebase-admin/firestore';
import { HttpsError, onCall } from 'firebase-functions/v2/https';
import {
  updateBookingSlotStatus,
  updateBookingSlotTimes,
} from './bookingAvailability';
import { transitionBookingStatus } from './bookingLifecycle';

if (getApps().length === 0) initializeApp();
const db = getFirestore();

export const verifyHandover = onCall(async (request) => {
  if (!request.auth) {
    throw new HttpsError('unauthenticated', 'Sign in is required.');
  }
  if (request.auth.token.role !== 'vendor') {
    throw new HttpsError('permission-denied', 'Vendor access is required.');
  }
  const {
    bookingId,
    renterUid,
    gearId,
    duration,
    serverTimestamp,
    billingUnit,
    rentalUnits,
    agreedRate,
    totalAmount,
    startAt: startAtIso,
    endAt: endAtIso,
  } =
    request.data || {};
  if (
    typeof bookingId !== 'string' ||
    typeof renterUid !== 'string' ||
    typeof gearId !== 'string' ||
    typeof duration !== 'number' ||
    typeof serverTimestamp !== 'string' ||
    !Number.isFinite(Date.parse(serverTimestamp))
  ) {
    throw new HttpsError('invalid-argument', 'The QR pass is invalid.');
  }

  const bookingRef = db.collection('bookings').doc(bookingId);
  await db.runTransaction(async (transaction) => {
    const bookingSnapshot = await transaction.get(bookingRef);
    if (!bookingSnapshot.exists) {
      throw new HttpsError('not-found', 'The booking does not exist.');
    }
    const booking = bookingSnapshot.data()!;
    const gearRef = db.collection('gear').doc(booking.gearId as string);
    const gearSnapshot = await transaction.get(gearRef);
    if (booking.vendorUid !== request.auth!.uid) {
      throw new HttpsError('permission-denied', 'This booking belongs to another vendor.');
    }
    if (
      booking.renterUid !== renterUid ||
      booking.gearId !== gearId ||
      booking.rentalHours !== duration ||
      booking.serverTimestamp?.toMillis() !== Date.parse(serverTimestamp)
    ) {
      throw new HttpsError('permission-denied', 'The QR pass does not match the booking.');
    }
    if (
      (billingUnit !== undefined && billingUnit !== (booking.billingUnit ?? 'hourly')) ||
      (rentalUnits !== undefined &&
        rentalUnits !== (booking.rentalUnits ?? booking.rentalHours)) ||
      (agreedRate !== undefined &&
        agreedRate !== (booking.agreedRate ?? booking.hourlyRate)) ||
      (totalAmount !== undefined && totalAmount !== booking.totalAmount) ||
      (startAtIso !== undefined &&
        (typeof startAtIso !== 'string' ||
          Date.parse(startAtIso) !== booking.startAt?.toMillis?.())) ||
      (endAtIso !== undefined &&
        (typeof endAtIso !== 'string' ||
          Date.parse(endAtIso) !== booking.endAt?.toMillis?.()))
    ) {
      throw new HttpsError(
        'permission-denied',
        'The QR pass rental terms do not match the booking.',
      );
    }
    const nextStatus = transitionBookingStatus(booking.status, 'active');
    if (nextStatus === booking.status) return;
    if (!gearSnapshot.exists) {
      throw new HttpsError('not-found', 'The listed gear no longer exists.');
    }
    const activatedAt = new Date();
    const rentalEnd = new Date(
      activatedAt.getTime() + Number(booking.rentalHours) * 60 * 60 * 1000,
    );
    const slots = updateBookingSlotStatus(
      gearSnapshot.data()!.occupiedSlots,
      bookingId,
      'active',
    );
    transaction.update(bookingRef, {
      status: nextStatus,
      activatedAt: Timestamp.fromDate(activatedAt),
      startAt: Timestamp.fromDate(activatedAt),
      endAt: Timestamp.fromDate(rentalEnd),
      updatedAt: FieldValue.serverTimestamp(),
    });
    transaction.update(gearRef, {
      occupiedSlots: updateBookingSlotTimes(
        slots,
        bookingId,
        activatedAt,
        rentalEnd,
      ),
      updatedAt: FieldValue.serverTimestamp(),
    });
  });
  return { status: 'active' };
});
