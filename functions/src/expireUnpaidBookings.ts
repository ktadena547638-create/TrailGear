import { getApps, initializeApp } from 'firebase-admin/app';
import { FieldValue, getFirestore, Timestamp } from 'firebase-admin/firestore';
import { onSchedule } from 'firebase-functions/v2/scheduler';
import { removeBookingSlot } from './bookingAvailability';
import { transitionBookingStatus } from './bookingLifecycle';

if (getApps().length === 0) initializeApp();
const db = getFirestore();

export const expireUnpaidBookings = onSchedule(
  { schedule: 'every 1 minutes', timeZone: 'UTC', retryCount: 3 },
  async () => {
    const cutoff = Timestamp.fromMillis(Date.now() - 15 * 60 * 1000);
    const pending = await db
      .collection('bookings')
      .where('status', '==', 'pending')
      .orderBy('createdAt', 'asc')
      .limit(200)
      .get();

    for (const candidate of pending.docs) {
      const createdAt = candidate.data().createdAt as Timestamp | undefined;
      if (!createdAt || createdAt.toMillis() > cutoff.toMillis()) break;
      const bookingRef = candidate.ref;
      const gearRef = db.collection('gear').doc(candidate.data().gearId as string);
      await db.runTransaction(async (transaction) => {
        const [bookingSnapshot, gearSnapshot] = await Promise.all([
          transaction.get(bookingRef),
          transaction.get(gearRef),
        ]);
        if (!bookingSnapshot.exists) return;
        const booking = bookingSnapshot.data()!;
        if (
          booking.status !== 'pending' ||
          !(booking.createdAt instanceof Timestamp) ||
          booking.createdAt.toMillis() > cutoff.toMillis()
        ) {
          return;
        }
        const nextStatus = transitionBookingStatus(booking.status, 'expired');
        if (!gearSnapshot.exists) {
          throw new Error(`Missing gear ${booking.gearId} for booking ${bookingRef.id}.`);
        }
        transaction.update(bookingRef, {
          status: nextStatus,
          expiredAt: FieldValue.serverTimestamp(),
          updatedAt: FieldValue.serverTimestamp(),
        });
        transaction.update(gearRef, {
          occupiedSlots: removeBookingSlot(
            gearSnapshot.data()!.occupiedSlots,
            bookingRef.id,
          ),
          updatedAt: FieldValue.serverTimestamp(),
        });
      });
    }
  },
);
