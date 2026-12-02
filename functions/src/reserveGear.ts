import { getApps, initializeApp } from 'firebase-admin/app';
import { FieldValue, getFirestore, Timestamp } from 'firebase-admin/firestore';
import { HttpsError, onCall } from 'firebase-functions/v2/https';
import { resolveSelectedAddOns } from './bookingAddOns';
import { bookingCapacity, hasAvailableCapacity } from './bookingLifecycle';

if (getApps().length === 0) initializeApp();
const db = getFirestore();

export const reserveGear = onCall(async (request) => {
  if (!request.auth) {
    throw new HttpsError('unauthenticated', 'Sign in is required.');
  }
  if (
    request.auth.token.role === 'vendor' ||
    request.auth.token.role === 'admin'
  ) {
    throw new HttpsError('permission-denied', 'Vendor accounts cannot rent gear.');
  }

  const { gearId, startAtMillis, addOnIds } = request.data || {};
  const billingUnit = request.data?.billingUnit ?? 'hourly';
  const rentalUnits = request.data?.rentalUnits ?? request.data?.rentalHours;
  if (
    typeof gearId !== 'string' ||
    gearId.trim().length === 0 ||
    typeof startAtMillis !== 'number' ||
    !Number.isSafeInteger(startAtMillis) ||
    !['hourly', 'daily'].includes(billingUnit) ||
    typeof rentalUnits !== 'number' ||
    !Number.isInteger(rentalUnits) ||
    rentalUnits < 1 ||
    rentalUnits > (billingUnit === 'hourly' ? 24 : 30)
  ) {
    throw new HttpsError('invalid-argument', 'The rental request is invalid.');
  }

  const startAt = new Date(startAtMillis);
  const now = Date.now();
  if (
    !Number.isFinite(startAt.getTime()) ||
    startAt.getTime() <= now ||
    startAt.getTime() > now + 90 * 24 * 60 * 60 * 1000
  ) {
    throw new HttpsError(
      'invalid-argument',
      'Choose a pickup time within the next 90 days.',
    );
  }
  const unitHours = billingUnit === 'daily' ? 24 : 1;
  const rentalHours = rentalUnits * unitHours;
  const endAt = new Date(startAt.getTime() + rentalHours * 60 * 60 * 1000);
  const gearRef = db.collection('gear').doc(gearId);
  const renterRef = db.collection('users').doc(request.auth.uid);
  const bookingRef = db.collection('bookings').doc();

  await db.runTransaction(async (transaction) => {
    const [gearSnapshot, renterSnapshot] = await Promise.all([
      transaction.get(gearRef),
      transaction.get(renterRef),
    ]);
    if (!gearSnapshot.exists) {
      throw new HttpsError('not-found', 'This gear is no longer listed.');
    }
    const gear = gearSnapshot.data()!;
    const occupiedSlots = gear.occupiedSlots ?? [];
    const stockCount = bookingCapacity(
      gear.stockCount,
      gear.stockCapacity,
      occupiedSlots,
    );
    if (stockCount < 1) {
      throw new HttpsError('failed-precondition', 'This gear is out of stock.');
    }
    if (
      gear.paused === true ||
      gear.rentable === false ||
      gear.condition === 'damaged' ||
      gear.condition === 'retired'
    ) {
      const message =
        gear.condition === 'damaged'
          ? 'This gear is unavailable while it needs repair.'
          : gear.condition === 'retired'
            ? 'This gear has been retired.'
            : 'This gear is temporarily unavailable.';
      throw new HttpsError('failed-precondition', message);
    }
    const rawRate = billingUnit === 'daily' ? gear.dailyRate : gear.hourlyRate;
    if (
      typeof rawRate !== 'number' ||
      !Number.isFinite(rawRate) ||
      rawRate <= 0 ||
      !Number.isSafeInteger(Math.round(rawRate * 100) * rentalUnits)
    ) {
      throw new HttpsError(
        'failed-precondition',
        'This gear has an invalid rental rate.',
      );
    }
    const rateCents = Math.round(rawRate * 100);
    const agreedRate = rateCents / 100;
    const selectedAddOns = resolveSelectedAddOns(
      gear,
      addOnIds,
      billingUnit,
      rentalUnits,
    );
    const totalCents = rateCents * rentalUnits + selectedAddOns.totalCents;
    if (!Number.isSafeInteger(totalCents)) {
      throw new HttpsError('failed-precondition', 'The booking total is invalid.');
    }
    const totalAmount = totalCents / 100;
    if (!hasAvailableCapacity(startAt, endAt, occupiedSlots, stockCount)) {
      throw new HttpsError(
        'already-exists',
        'This pickup time is no longer available.',
      );
    }
    if (
      typeof gear.vendorUid !== 'string' ||
      typeof gear.hubId !== 'string' ||
      typeof gear.hubName !== 'string'
    ) {
      throw new HttpsError(
        'failed-precondition',
        'This gear listing is incomplete.',
      );
    }

    const renter = renterSnapshot.data() ?? {};
    const displayName =
      renter.displayName ??
      request.auth!.token.name ??
      request.auth!.token.email ??
      'TrailGear renter';
    const photoUrl = renter.selfieUrl ?? request.auth!.token.picture ?? null;
    const createdAt = FieldValue.serverTimestamp();
    transaction.update(gearRef, {
      stockCapacity: stockCount,
      occupiedSlots: [
        ...occupiedSlots,
        {
          bookingId: bookingRef.id,
          startAt: Timestamp.fromDate(startAt),
          endAt: Timestamp.fromDate(endAt),
          status: 'pending',
        },
      ],
      updatedAt: FieldValue.serverTimestamp(),
    });
    transaction.create(bookingRef, {
      gearId,
      gearName: typeof gear.name === 'string' ? gear.name : 'Gear',
      hubId: gear.hubId,
      hubName: gear.hubName,
      vendorUid: gear.vendorUid,
      renterUid: request.auth!.uid,
      renterName: typeof displayName === 'string' ? displayName : 'TrailGear renter',
      ...(typeof photoUrl === 'string' ? { renterPhotoUrl: photoUrl } : {}),
      rentalHours,
      rentalUnits,
      billingUnit,
      agreedRate,
      hourlyRate: billingUnit === 'hourly' ? agreedRate : gear.hourlyRate,
      dailyRate: billingUnit === 'daily' ? agreedRate : gear.dailyRate,
      totalAmount,
      addOns: selectedAddOns.addOns,
      addOnsTotal: selectedAddOns.totalCents / 100,
      currency: 'php',
      startAt: Timestamp.fromDate(startAt),
      endAt: Timestamp.fromDate(endAt),
      status: 'pending',
      createdAt,
      serverTimestamp: FieldValue.serverTimestamp(),
    });
  });

  return { bookingId: bookingRef.id };
});
