import { getApps, initializeApp } from 'firebase-admin/app';
import {
  FieldValue,
  getFirestore,
  Timestamp,
} from 'firebase-admin/firestore';
import { randomUUID } from 'node:crypto';
import { HttpsError, onCall } from 'firebase-functions/v2/https';
import { removeBookingSlot, updateBookingSlotTimes } from './bookingAvailability.js';
import { bookingCapacity, hasAvailableCapacity } from './bookingLifecycle.js';

if (getApps().length === 0) initializeApp();
const db = getFirestore();

type ChangeMode = 'edit' | 'extend' | 'shorten' | 'cancel';

interface ChangePlan {
  booking: FirebaseFirestore.DocumentData;
  gear: FirebaseFirestore.DocumentData;
  mode: ChangeMode;
  startAt: Date;
  endAt: Date;
  rentalUnits: number;
  rentalHours: number;
  newTotal: number;
  addOnsTotal: number;
  adjustment: number;
  cancelled: boolean;
}

function assertRenter(request: Parameters<Parameters<typeof onCall>[0]>[0]) {
  if (!request.auth) {
    throw new HttpsError('unauthenticated', 'Sign in is required.');
  }
  if (request.auth.token.role === 'vendor' || request.auth.token.role === 'admin') {
    throw new HttpsError('permission-denied', 'Only renters can change bookings.');
  }
}

function dateValue(value: unknown): Date | null {
  if (value instanceof Timestamp) return value.toDate();
  return value instanceof Date ? value : null;
}

function validateChange(
  bookingId: string,
  booking: FirebaseFirestore.DocumentData,
  gear: FirebaseFirestore.DocumentData,
  mode: ChangeMode,
  input: Record<string, unknown>,
): ChangePlan {
  if (mode === 'cancel') {
    if (!['pending', 'paid'].includes(booking.status)) {
      throw new HttpsError(
        'failed-precondition',
        'Only unpaid or paid bookings can be canceled before pickup.',
      );
    }
    const startAt = dateValue(booking.startAt) ?? new Date();
    const endAt = dateValue(booking.endAt) ?? startAt;
    return {
      booking,
      gear,
      mode,
      startAt,
      endAt,
      rentalUnits: Number(booking.rentalUnits) || Number(booking.rentalHours) || 1,
      rentalHours: Number(booking.rentalHours) || 1,
      newTotal: Number(booking.totalAmount) || 0,
      addOnsTotal: Number(booking.addOnsTotal) || 0,
      adjustment: booking.status === 'paid'
        ? -(Number(booking.totalAmount) || 0)
        : 0,
      cancelled: true,
    };
  }

  const billingUnit = booking.billingUnit === 'daily' ? 'daily' : 'hourly';
  const existingUnits = Number(booking.rentalUnits) ||
    (billingUnit === 'daily'
      ? Math.ceil((Number(booking.rentalHours) || 24) / 24)
      : Number(booking.rentalHours) || 1);
  const rentalUnits = input.rentalUnits;
  if (
    typeof rentalUnits !== 'number' ||
    !Number.isInteger(rentalUnits) ||
    rentalUnits < 1 ||
    rentalUnits > (billingUnit === 'daily' ? 30 : 24)
  ) {
    throw new HttpsError('invalid-argument', 'Choose a valid rental duration.');
  }
  if (
    (mode === 'extend' && rentalUnits <= existingUnits) ||
    (mode === 'shorten' && rentalUnits >= existingUnits)
  ) {
    throw new HttpsError(
      'invalid-argument',
      'Choose a duration that matches the requested extension or shortening.',
    );
  }

  const status = booking.status;
  if (mode === 'edit' && !['pending', 'paid'].includes(status)) {
    throw new HttpsError(
      'failed-precondition',
      'Only unpaid or paid bookings can be edited before pickup.',
    );
  }
  if (mode !== 'edit' && status !== 'active') {
    throw new HttpsError(
      'failed-precondition',
      'Only an active rental can be extended or shortened.',
    );
  }
  if (
    gear.paused === true ||
    gear.rentable === false ||
    gear.condition === 'damaged' ||
    gear.condition === 'retired'
  ) {
    throw new HttpsError(
      'failed-precondition',
      'This gear is temporarily unavailable for booking changes.',
    );
  }

  let startAt: Date;
  if (mode === 'edit') {
    const startAtMillis = input.startAtMillis;
    if (
      typeof startAtMillis !== 'number' ||
      !Number.isSafeInteger(startAtMillis)
    ) {
      throw new HttpsError('invalid-argument', 'Choose a valid pickup time.');
    }
    startAt = new Date(startAtMillis);
    if (
      startAt.getTime() <= Date.now() ||
      startAt.getTime() > Date.now() + 90 * 24 * 60 * 60 * 1000
    ) {
      throw new HttpsError(
        'invalid-argument',
        'Choose a pickup time within the next 90 days.',
      );
    }
  } else {
    startAt =
      dateValue(booking.activatedAt) ??
      dateValue(booking.startAt) ??
      new Date();
  }
  const unitHours = billingUnit === 'daily' ? 24 : 1;
  const rentalHours = rentalUnits * unitHours;
  const endAt = new Date(startAt.getTime() + rentalHours * 60 * 60 * 1000);
  const slots = Array.isArray(gear.occupiedSlots)
    ? gear.occupiedSlots.filter(
        (slot: { bookingId?: string }) => slot.bookingId !== bookingId,
      )
    : gear.occupiedSlots;
  const capacity = bookingCapacity(gear.stockCount, gear.stockCapacity, slots);
  if (
    !hasAvailableCapacity(
      startAt,
      endAt,
      slots,
      capacity,
    )
  ) {
    throw new HttpsError(
      'already-exists',
      'This time conflicts with another booking. Choose a different time or duration.',
    );
  }
  const agreedRate = Number(booking.agreedRate) ||
    Number(booking.hourlyRate) ||
    (billingUnit === 'daily' ? Number(gear.dailyRate) : Number(gear.hourlyRate));
  if (!Number.isFinite(agreedRate) || agreedRate <= 0) {
    throw new HttpsError(
      'failed-precondition',
      'The agreed rental rate is not available.',
    );
  }
  const addOns = Array.isArray(booking.addOns) ? booking.addOns : [];
  const addOnUnitCents = addOns.reduce((total, addOn) => {
    const rate = Number(billingUnit === 'daily' ? addOn.dailyRate : addOn.hourlyRate);
    if (!Number.isFinite(rate) || rate < 0) {
      throw new HttpsError(
        'failed-precondition',
        'The selected add-on pricing is invalid.',
      );
    }
    return total + Math.round(rate * 100);
  }, 0);
  const addOnsTotal = addOnUnitCents * rentalUnits / 100;
  const newTotalCents =
    Math.round(agreedRate * 100) * rentalUnits + addOnUnitCents * rentalUnits;
  const newTotal = newTotalCents / 100;
  const adjustment = booking.status === 'pending'
    ? 0
    : Math.round((newTotal - (Number(booking.totalAmount) || 0)) * 100) / 100;
  return {
    booking,
    gear,
    mode,
    startAt,
    endAt,
    rentalUnits,
    rentalHours,
    newTotal,
    addOnsTotal,
    adjustment,
    cancelled: false,
  };
}

async function loadPlan(
  bookingId: string,
  mode: ChangeMode,
  input: Record<string, unknown>,
  uid: string,
): Promise<ChangePlan> {
  const bookingSnapshot = await db.collection('bookings').doc(bookingId).get();
  if (!bookingSnapshot.exists) {
    throw new HttpsError('not-found', 'The booking does not exist.');
  }
  const booking = bookingSnapshot.data()!;
  if (booking.renterUid !== uid) {
    throw new HttpsError('permission-denied', 'This booking belongs to another renter.');
  }
  const gearSnapshot = await db.collection('gear').doc(booking.gearId).get();
  if (!gearSnapshot.exists) {
    throw new HttpsError('not-found', 'The listed gear no longer exists.');
  }
  return validateChange(bookingId, booking, gearSnapshot.data()!, mode, input);
}

function parseRequest(data: unknown): {
  bookingId: string;
  mode: ChangeMode;
  input: Record<string, unknown>;
} {
  if (typeof data !== 'object' || data === null) {
    throw new HttpsError('invalid-argument', 'A booking change is required.');
  }
  const value = data as Record<string, unknown>;
  const modes: ChangeMode[] = ['edit', 'extend', 'shorten', 'cancel'];
  if (
    typeof value.bookingId !== 'string' ||
    value.bookingId.length === 0 ||
    typeof value.mode !== 'string' ||
    !modes.includes(value.mode as ChangeMode)
  ) {
    throw new HttpsError('invalid-argument', 'The booking change is invalid.');
  }
  return {
    bookingId: value.bookingId,
    mode: value.mode as ChangeMode,
    input: value,
  };
}

export const previewBookingChange = onCall(async (request) => {
  assertRenter(request);
  const { bookingId, mode, input } = parseRequest(request.data);
  const plan = await loadPlan(bookingId, mode, input, request.auth!.uid);
  return {
    newTotal: plan.newTotal,
    adjustment: plan.adjustment,
    billingUnit: plan.booking.billingUnit ?? 'hourly',
    rentalUnits: plan.rentalUnits,
    startAtMillis: plan.startAt.getTime(),
    endAtMillis: plan.endAt.getTime(),
    expectedTotalAmount: Number(plan.booking.totalAmount) || 0,
    expectedStartAtMillis: dateValue(plan.booking.startAt)?.getTime() ?? 0,
    expectedEndAtMillis: dateValue(plan.booking.endAt)?.getTime() ?? 0,
    cancellation: plan.cancelled,
    localSimulation:
      process.env.FUNCTIONS_EMULATOR === 'true' &&
      process.env.GCLOUD_PROJECT === 'demo-trailgear',
  };
});

export const applyBookingChange = onCall(async (request) => {
  assertRenter(request);
  const { bookingId, mode, input } = parseRequest(request.data);
  const bookingRef = db.collection('bookings').doc(bookingId);
  const receiptRef = db
    .collection('test_inbox')
    .doc(`${bookingId}_adjustment_${randomUUID()}`);
  let adjustment = 0;
  let newTotal = 0;
  await db.runTransaction(async (transaction) => {
    const bookingSnapshot = await transaction.get(bookingRef);
    if (!bookingSnapshot.exists) {
      throw new HttpsError('not-found', 'The booking does not exist.');
    }
    const booking = bookingSnapshot.data()!;
    if (booking.renterUid !== request.auth!.uid) {
      throw new HttpsError('permission-denied', 'This booking belongs to another renter.');
    }
    const gearRef = db.collection('gear').doc(booking.gearId as string);
    const gearSnapshot = await transaction.get(gearRef);
    if (!gearSnapshot.exists) {
      throw new HttpsError('not-found', 'The listed gear no longer exists.');
    }
    const plan = validateChange(bookingId, booking, gearSnapshot.data()!, mode, input);
    if (
      (input.expectedTotalAmount !== undefined &&
        Number(input.expectedTotalAmount) !== Number(booking.totalAmount)) ||
      (input.expectedStartAtMillis !== undefined &&
        Number(input.expectedStartAtMillis) !==
          (dateValue(booking.startAt)?.getTime() ?? 0)) ||
      (input.expectedEndAtMillis !== undefined &&
        Number(input.expectedEndAtMillis) !==
          (dateValue(booking.endAt)?.getTime() ?? 0))
    ) {
      throw new HttpsError(
        'aborted',
        'This booking changed after the estimate. Review the updated amount and try again.',
      );
    }
    adjustment = plan.adjustment;
    newTotal = plan.newTotal;
    if (
      adjustment !== 0 &&
      !(
        process.env.FUNCTIONS_EMULATOR === 'true' &&
        process.env.GCLOUD_PROJECT === 'demo-trailgear'
      )
    ) {
      throw new HttpsError(
        'failed-precondition',
        'Price adjustments are only simulated in the local emulator.',
      );
    }
    if (plan.cancelled) {
      transaction.update(bookingRef, {
        status: 'cancelled',
        cancelledAt: FieldValue.serverTimestamp(),
        cancellationAdjustment: adjustment,
        adjustmentStatus: adjustment === 0 ? 'none' : 'simulated',
        updatedAt: FieldValue.serverTimestamp(),
      });
      transaction.update(gearRef, {
        occupiedSlots: removeBookingSlot(
          gearSnapshot.data()!.occupiedSlots,
          bookingId,
        ),
        updatedAt: FieldValue.serverTimestamp(),
      });
    } else {
      const currentSlots = gearSnapshot.data()!.occupiedSlots;
      const updatedSlots = updateBookingSlotTimes(
        currentSlots,
        bookingId,
        plan.startAt,
        plan.endAt,
      );
      transaction.update(bookingRef, {
        rentalUnits: plan.rentalUnits,
        rentalHours: plan.rentalHours,
        totalAmount: plan.newTotal,
        addOnsTotal: plan.addOnsTotal,
        startAt: Timestamp.fromDate(plan.startAt),
        endAt: Timestamp.fromDate(plan.endAt),
        priceAdjustment: adjustment,
        adjustmentStatus: adjustment === 0 ? 'none' : 'simulated',
        updatedAt: FieldValue.serverTimestamp(),
      });
      transaction.update(gearRef, {
        occupiedSlots: updatedSlots,
        updatedAt: FieldValue.serverTimestamp(),
      });
    }
    if (adjustment !== 0) {
      const description = adjustment > 0
        ? 'Local simulated rental charge adjustment'
        : 'Local simulated refund adjustment';
      transaction.create(receiptRef, {
        type: 'adjustment',
        bookingId,
        renterUid: booking.renterUid,
        vendorUid: booking.vendorUid,
        gearName: booking.gearName,
        hubName: booking.hubName,
        currency: booking.currency ?? 'php',
        total: Math.abs(adjustment),
        adjustmentAmount: adjustment,
        noMoneyMoved: true,
        paymentStatus: 'simulated',
        items: [{ description, quantity: 1, amount: Math.abs(adjustment) }],
        createdAt: FieldValue.serverTimestamp(),
      });
    }
  });
  return {
    status: mode === 'cancel' ? 'cancelled' : 'updated',
    adjustment,
    newTotal,
    simulated: adjustment !== 0,
    noMoneyMoved: adjustment !== 0,
  };
});
