import { getApps, initializeApp } from 'firebase-admin/app';
import { FieldValue, getFirestore } from 'firebase-admin/firestore';
import { logger } from 'firebase-functions';
import { onRequest } from 'firebase-functions/v2/https';
import { defineSecret } from 'firebase-functions/params';
import Stripe from 'stripe';
import { updateBookingSlotStatus } from './bookingAvailability';
import { transitionBookingStatus } from './bookingLifecycle';

if (getApps().length === 0) initializeApp();
const db = getFirestore();
const stripeSecret = defineSecret('STRIPE_SECRET_KEY');
const webhookSecret = defineSecret('STRIPE_WEBHOOK_SECRET');

export const stripeWebhook = onRequest(
  { secrets: [stripeSecret, webhookSecret] },
  async (request, response) => {
    const signature = request.header('stripe-signature');
    if (!signature) {
      response.status(400).send('Missing Stripe signature.');
      return;
    }

    let event: Stripe.Event;
    try {
      event = new Stripe(stripeSecret.value()).webhooks.constructEvent(
        request.rawBody,
        signature,
        webhookSecret.value(),
      );
    } catch {
      logger.warn('Rejected a Stripe webhook with an invalid signature.');
      response.status(400).send('Invalid Stripe webhook signature.');
      return;
    }

    if (event.type === 'payment_intent.succeeded') {
      const intent = event.data.object as Stripe.PaymentIntent;
      const bookingId = intent.metadata.bookingId;
      if (bookingId) {
        const bookingRef = db.collection('bookings').doc(bookingId);
        let shouldRefund = false;
        await db.runTransaction(async (transaction) => {
          const bookingSnapshot = await transaction.get(bookingRef);
          if (!bookingSnapshot.exists) return;
          const booking = bookingSnapshot.data()!;
          const gearRef = db.collection('gear').doc(booking.gearId as string);
          const gearSnapshot = await transaction.get(gearRef);
          if (booking.status === 'expired') {
            shouldRefund = true;
            return;
          }
          if (booking.status !== 'pending') return;
          const nextStatus = transitionBookingStatus(booking.status, 'paid');
          if (!gearSnapshot.exists) {
            throw new Error(`Missing gear ${booking.gearId} for booking ${bookingId}.`);
          }
          transaction.update(bookingRef, {
            status: nextStatus,
            paymentIntentId: intent.id,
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
        });
        if (shouldRefund) {
          await new Stripe(stripeSecret.value()).refunds.create(
            { payment_intent: intent.id },
            { idempotencyKey: `trailgear-expired-refund-${bookingId}` },
          );
        }
      }
    }
    response.status(200).send({ received: true });
  },
);
