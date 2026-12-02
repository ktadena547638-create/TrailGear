import { getApps, initializeApp } from 'firebase-admin/app';
import { FieldValue, getFirestore } from 'firebase-admin/firestore';
import { HttpsError, onCall } from 'firebase-functions/v2/https';
import { defineSecret } from 'firebase-functions/params';
import Stripe from 'stripe';
import { removeBookingSlot } from './bookingAvailability';
import { transitionBookingStatus } from './bookingLifecycle';
import { returnReceipt } from './receipts';

if (getApps().length === 0) initializeApp();
const db = getFirestore();
const stripeSecret = defineSecret('STRIPE_SECRET_KEY');

export const processRentalReturn = onCall(
  { secrets: [stripeSecret] },
  async (request) => {
    if (!request.auth) {
      throw new HttpsError('unauthenticated', 'Sign in is required.');
    }
    if (request.auth.token.role !== 'vendor') {
      throw new HttpsError('permission-denied', 'Vendor access is required.');
    }
    const bookingId = request.data?.bookingId;
    if (typeof bookingId !== 'string') {
      throw new HttpsError('invalid-argument', 'A booking ID is required.');
    }

    const bookingRef = db.collection('bookings').doc(bookingId);
    const receiptRef = db.collection('test_inbox').doc(`${bookingId}_returned`);
    const initialSnapshot = await bookingRef.get();
    if (!initialSnapshot.exists) {
      throw new HttpsError('not-found', 'The booking does not exist.');
    }
    const initialBooking = initialSnapshot.data()!;
    if (initialBooking.vendorUid !== request.auth.uid) {
      throw new HttpsError('permission-denied', 'This booking belongs to another vendor.');
    }
    if (initialBooking.status === 'returned') {
      return {
        status: 'returned',
        lateFeeAmount: Number(initialBooking.lateFeeAmount) || 0,
        lateFeeStatus: initialBooking.lateFeeStatus || 'none',
      };
    }
    transitionBookingStatus(initialBooking.status, 'returned');

    const gearRef = db.collection('gear').doc(initialBooking.gearId as string);
    const gearSnapshot = await gearRef.get();
    if (!gearSnapshot.exists) {
      throw new HttpsError('not-found', 'The listed gear no longer exists.');
    }
    const gear = gearSnapshot.data()!;
    const activatedAt = initialBooking.activatedAt?.toDate?.();
    if (!(activatedAt instanceof Date)) {
      throw new HttpsError('failed-precondition', 'The rental has no activation time.');
    }
    const deadline = activatedAt.getTime() +
      Number(initialBooking.rentalHours) * 60 * 60 * 1000;
    const lateHours = Math.max(0, Math.ceil((Date.now() - deadline) / 3600000));
    const billingUnit = initialBooking.billingUnit === 'daily' ? 'daily' : 'hourly';
    const agreedRate = Number(initialBooking.agreedRate) ||
      Number(initialBooking.hourlyRate) ||
      Number(gear.hourlyRate) ||
      0;
    const addOnRate = (Array.isArray(initialBooking.addOns)
      ? initialBooking.addOns
      : []
    ).reduce(
      (total: number, addOn: Record<string, unknown>) =>
        total +
        (Number(
          billingUnit === 'daily' ? addOn.dailyRate : addOn.hourlyRate,
        ) || 0),
      0,
    );
    const lateUnits = billingUnit === 'daily' ? Math.ceil(lateHours / 24) : lateHours;
    const lateFeeAmount = lateUnits * Math.max(0, agreedRate + addOnRate);
    let lateFeeStatus: 'none' | 'paid' | 'due' = 'none';
    let lateFeePaymentIntentId: string | null = null;
    if (lateFeeAmount > 0) {
      lateFeeStatus = 'due';
      const originalIntentId = initialBooking.paymentIntentId as string | undefined;
      if (
        process.env.FUNCTIONS_EMULATOR !== 'true' &&
        originalIntentId
      ) {
        const stripe = new Stripe(stripeSecret.value());
        const originalIntent = await stripe.paymentIntents.retrieve(originalIntentId);
        const paymentMethodId = typeof originalIntent.payment_method === 'string'
          ? originalIntent.payment_method
          : originalIntent.payment_method?.id;
        const customerId = typeof originalIntent.customer === 'string'
          ? originalIntent.customer
          : originalIntent.customer?.id;
        if (paymentMethodId && customerId) {
          try {
            const feeIntent = await stripe.paymentIntents.create(
              {
                amount: Math.round(lateFeeAmount * 100),
                currency: 'php',
                customer: customerId,
                payment_method: paymentMethodId,
                confirm: true,
                off_session: true,
                metadata: { bookingId, renterUid: initialBooking.renterUid },
              },
              { idempotencyKey: `trailgear-late-fee-${bookingId}` },
            );
            lateFeeStatus = feeIntent.status === 'succeeded' ? 'paid' : 'due';
            lateFeePaymentIntentId = feeIntent.id;
          } catch (error) {
            if (!(error instanceof Stripe.errors.StripeError)) throw error;
            lateFeeStatus = 'due';
          }
        }
      }
    }

    const vendorRevenueRef = db.collection('vendorRevenue').doc(
      `${initialBooking.vendorUid}_${new Date().toISOString().slice(0, 10)}`,
    );
    const userRef = db.collection('users').doc(initialBooking.renterUid as string);
    let alreadyReturned = false;
    let finalLateFeeAmount = lateFeeAmount;
    let finalLateFeeStatus = lateFeeStatus;
    await db.runTransaction(async (transaction) => {
      const [bookingSnapshot, currentGear, userSnapshot] = await Promise.all([
          transaction.get(bookingRef),
          transaction.get(gearRef),
          transaction.get(userRef),
        ]);
      if (!bookingSnapshot.exists) {
        throw new HttpsError('not-found', 'The booking does not exist.');
      }
      const booking = bookingSnapshot.data()!;
      if (booking.status === 'returned') {
        alreadyReturned = true;
        finalLateFeeAmount = Number(booking.lateFeeAmount) || 0;
        finalLateFeeStatus = booking.lateFeeStatus || 'none';
        return;
      }
      const nextStatus = transitionBookingStatus(booking.status, 'returned');
      if (!currentGear.exists) {
        throw new HttpsError('not-found', 'The listed gear no longer exists.');
      }
      const baseRevenueCents = Math.round(Number(booking.totalAmount) * 100);
      const lateRevenueCents = lateFeeStatus === 'paid'
        ? Math.round(lateFeeAmount * 100)
        : 0;
      transaction.update(bookingRef, {
        status: nextStatus,
        returnedAt: FieldValue.serverTimestamp(),
        lateHours,
        lateFeeAmount,
        lateFeeStatus,
        ...(lateFeePaymentIntentId ? { lateFeePaymentIntentId } : {}),
        updatedAt: FieldValue.serverTimestamp(),
      });
      transaction.update(gearRef, {
        occupiedSlots: removeBookingSlot(currentGear.data()!.occupiedSlots, bookingId),
        updatedAt: FieldValue.serverTimestamp(),
      });
      transaction.create(
        receiptRef,
        returnReceipt(bookingId, booking, lateFeeAmount, lateFeeStatus),
      );
      transaction.set(
        vendorRevenueRef,
        {
          vendorUid: booking.vendorUid,
          date: new Date().toISOString().slice(0, 10),
          revenueCents: FieldValue.increment(baseRevenueCents + lateRevenueCents),
          lateFeeDueCents: FieldValue.increment(
            lateFeeStatus === 'paid' ? 0 : Math.round(lateFeeAmount * 100),
          ),
          bookingCount: FieldValue.increment(1),
          updatedAt: FieldValue.serverTimestamp(),
        },
        { merge: true },
      );
      if (userSnapshot.exists) {
        transaction.update(userRef, {
          selfieDeleteAt: new Date(Date.now() + 24 * 60 * 60 * 1000),
        });
      }
    });

    return {
      status: 'returned',
      lateFeeAmount: finalLateFeeAmount,
      lateFeeStatus: finalLateFeeStatus,
      alreadyReturned,
    };
  },
);
