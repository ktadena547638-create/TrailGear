import { getApps, initializeApp } from 'firebase-admin/app';
import { FieldValue, getFirestore } from 'firebase-admin/firestore';
import { getAuth } from 'firebase-admin/auth';
import { HttpsError, onCall } from 'firebase-functions/v2/https';
import { defineSecret } from 'firebase-functions/params';
import Stripe from 'stripe';
import { updateBookingSlotStatus } from './bookingAvailability';
import { transitionBookingStatus } from './bookingLifecycle';
import { paymentReceipt } from './receipts';

if (getApps().length === 0) initializeApp();
const db = getFirestore();
const stripeSecret = defineSecret('STRIPE_SECRET_KEY');

function stripeClient(): Stripe {
  return new Stripe(stripeSecret.value());
}

function requireRenter(claims: Record<string, unknown>): void {
  if (claims.role === 'vendor' || claims.role === 'admin') {
    throw new HttpsError(
      'permission-denied',
      'Vendor and admin accounts cannot rent gear.',
    );
  }
}

export const createPaymentIntent = onCall(
  { secrets: [stripeSecret] },
  async (request) => {
    if (process.env.FUNCTIONS_EMULATOR === 'true') {
      throw new HttpsError(
        'failed-precondition',
        'Use simulateEmulatorPayment for local checkout.',
      );
    }
    if (!request.auth) {
      throw new HttpsError('unauthenticated', 'Sign in is required.');
    }
    requireRenter(request.auth.token);
    const bookingId = request.data?.bookingId;
    if (typeof bookingId !== 'string' || bookingId.length < 1) {
      throw new HttpsError('invalid-argument', 'A booking ID is required.');
    }

    const bookingRef = db.collection('bookings').doc(bookingId);
    const bookingSnapshot = await bookingRef.get();
    if (!bookingSnapshot.exists) {
      throw new HttpsError('not-found', 'The booking does not exist.');
    }
    const booking = bookingSnapshot.data()!;
    if (booking.renterUid !== request.auth.uid) {
      throw new HttpsError('permission-denied', 'This booking belongs to another renter.');
    }
    if (booking.status !== 'pending') {
      throw new HttpsError('failed-precondition', 'This booking is not awaiting payment.');
    }
    const amount = Math.round(Number(booking.totalAmount) * 100);
    if (!Number.isSafeInteger(amount) || amount < 100) {
      throw new HttpsError('failed-precondition', 'The booking amount is invalid.');
    }

    const userRef = db.collection('users').doc(request.auth.uid);
    const userSnapshot = await userRef.get();
    const profile = userSnapshot.data() || {};
    let customerId = profile.stripeCustomerId as string | undefined;
    if (!customerId) {
      const authUser = await getAuth().getUser(request.auth.uid);
      const customer = await stripeClient().customers.create(
        {
          email: authUser.email,
          name: authUser.displayName,
          metadata: { firebaseUid: request.auth.uid },
        },
        { idempotencyKey: `trailgear-customer-${request.auth.uid}` },
      );
      customerId = customer.id;
      await userRef.set(
        { stripeCustomerId: customerId, updatedAt: FieldValue.serverTimestamp() },
        { merge: true },
      );
    }

    const paymentIntent = await stripeClient().paymentIntents.create(
      {
        amount,
        currency: 'php',
        customer: customerId,
        setup_future_usage: 'off_session',
        automatic_payment_methods: { enabled: true },
        metadata: {
          bookingId,
          renterUid: request.auth.uid,
          vendorUid: booking.vendorUid,
        },
      },
      { idempotencyKey: `trailgear-booking-${bookingId}` },
    );
    await bookingRef.update({
      paymentIntentId: paymentIntent.id,
      updatedAt: FieldValue.serverTimestamp(),
    });

    return {
      clientSecret: paymentIntent.client_secret,
      paymentIntentId: paymentIntent.id,
    };
  },
);

export const confirmPaymentIntent = onCall(
  { secrets: [stripeSecret] },
  async (request) => {
    if (process.env.FUNCTIONS_EMULATOR === 'true') {
      throw new HttpsError(
        'failed-precondition',
        'Stripe confirmation is unavailable in the local emulator.',
      );
    }
    if (!request.auth) {
      throw new HttpsError('unauthenticated', 'Sign in is required.');
    }
    requireRenter(request.auth.token);
    const { bookingId, paymentIntentId } = request.data || {};
    if (typeof bookingId !== 'string' || typeof paymentIntentId !== 'string') {
      throw new HttpsError('invalid-argument', 'Booking and payment IDs are required.');
    }
    const paymentIntent = await stripeClient().paymentIntents.retrieve(paymentIntentId);
    if (
      paymentIntent.status !== 'succeeded' ||
      paymentIntent.metadata.bookingId !== bookingId ||
      paymentIntent.metadata.renterUid !== request.auth.uid
    ) {
      throw new HttpsError('failed-precondition', 'Stripe has not confirmed this payment.');
    }

    const bookingRef = db.collection('bookings').doc(bookingId);
    const receiptRef = db.collection('test_inbox').doc(`${bookingId}_paid`);
    await db.runTransaction(async (transaction) => {
      const bookingSnapshot = await transaction.get(bookingRef);
      if (!bookingSnapshot.exists) {
        throw new HttpsError('not-found', 'The booking does not exist.');
      }
      const booking = bookingSnapshot.data()!;
      if (booking.renterUid !== request.auth!.uid) {
        throw new HttpsError('permission-denied', 'This booking belongs to another renter.');
      }
      const nextStatus = transitionBookingStatus(booking.status, 'paid');
      if (nextStatus === booking.status) return;
      const gearRef = db.collection('gear').doc(booking.gearId as string);
      const gearSnapshot = await transaction.get(gearRef);
      if (!gearSnapshot.exists) {
        throw new HttpsError('not-found', 'The listed gear no longer exists.');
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
    return { status: 'paid' };
  },
);
