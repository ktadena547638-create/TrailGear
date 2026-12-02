import { getApps, initializeApp } from 'firebase-admin/app';
import { FieldValue, getFirestore, Timestamp } from 'firebase-admin/firestore';
import { HttpsError, onCall } from 'firebase-functions/v2/https';
import { resolveSelectedAddOns } from './bookingAddOns';
import { bookingCapacity, hasAvailableCapacity } from './bookingLifecycle';

if (getApps().length === 0) initializeApp();
const db = getFirestore();
const maxCartItems = 20;

interface CartItemRequest {
  gearId: string;
  addOnIds?: string[];
}

export const reserveCart = onCall(async (request) => {
  if (
    process.env.FUNCTIONS_EMULATOR !== 'true' ||
    process.env.GCLOUD_PROJECT !== 'demo-trailgear'
  ) {
    throw new HttpsError(
      'failed-precondition',
      'Multi-item checkout is only available in the local demo emulators.',
    );
  }
  if (!request.auth) {
    throw new HttpsError('unauthenticated', 'Sign in is required.');
  }
  if (
    request.auth.token.role === 'vendor' ||
    request.auth.token.role === 'admin'
  ) {
    throw new HttpsError('permission-denied', 'Vendor accounts cannot rent gear.');
  }

  const { items, startAtMillis, billingUnit, rentalUnits } = request.data || {};
  if (
    !Array.isArray(items) ||
    items.length < 1 ||
    items.length > maxCartItems ||
    items.some(
      (item) =>
        typeof item !== 'object' ||
        item === null ||
        typeof item.gearId !== 'string' ||
        item.gearId.trim().length === 0 ||
        (item.addOnIds !== undefined &&
          (!Array.isArray(item.addOnIds) ||
            item.addOnIds.some((id: unknown) => typeof id !== 'string'))),
    ) ||
    new Set(items.map((item: CartItemRequest) => item.gearId)).size !==
      items.length ||
    typeof startAtMillis !== 'number' ||
    !Number.isSafeInteger(startAtMillis) ||
    !['hourly', 'daily'].includes(billingUnit) ||
    typeof rentalUnits !== 'number' ||
    !Number.isInteger(rentalUnits) ||
    rentalUnits < 1 ||
    rentalUnits > (billingUnit === 'hourly' ? 24 : 30)
  ) {
    throw new HttpsError('invalid-argument', 'The cart rental request is invalid.');
  }

  const startAt = new Date(startAtMillis);
  if (
    !Number.isFinite(startAt.getTime()) ||
    startAt.getTime() <= Date.now() ||
    startAt.getTime() > Date.now() + 90 * 24 * 60 * 60 * 1000
  ) {
    throw new HttpsError(
      'invalid-argument',
      'Choose a pickup time within the next 90 days.',
    );
  }
  const unitHours = billingUnit === 'daily' ? 24 : 1;
  const rentalHours = rentalUnits * unitHours;
  const endAt = new Date(startAt.getTime() + rentalHours * 60 * 60 * 1000);
  const gearRefs = items.map((item: CartItemRequest) =>
    db.collection('gear').doc(item.gearId),
  );
  const bookingRefs = items.map(() => db.collection('bookings').doc());
  const checkoutRef = db.collection('checkouts').doc();
  const renterRef = db.collection('users').doc(request.auth.uid);
  let totalCents = 0;

  await db.runTransaction(async (transaction) => {
    const [gearSnapshots, renterSnapshot] = await Promise.all([
      Promise.all(gearRefs.map((reference) => transaction.get(reference))),
      transaction.get(renterRef),
    ]);
    const verified: {
      gear: FirebaseFirestore.DocumentData;
      stockCount: number;
      rateCents: number;
      addOns: ReturnType<typeof resolveSelectedAddOns>['addOns'];
      addOnsTotalCents: number;
    }[] = [];
    let sharedHubId: string | undefined;
    let transactionTotalCents = 0;

    for (let index = 0; index < items.length; index += 1) {
      const snapshot = gearSnapshots[index];
      if (!snapshot.exists) {
        throw new HttpsError('not-found', 'A cart item is no longer listed.');
      }
      const gear = snapshot.data()!;
      const slots = gear.occupiedSlots ?? [];
      const stockCount = bookingCapacity(
        gear.stockCount,
        gear.stockCapacity,
        slots,
      );
      if (stockCount < 1) {
        throw new HttpsError('failed-precondition', 'A cart item is out of stock.');
      }
      if (
        gear.paused === true ||
        gear.rentable === false ||
        gear.condition === 'damaged' ||
        gear.condition === 'retired'
      ) {
        throw new HttpsError(
          'failed-precondition',
          'A cart item is temporarily unavailable.',
        );
      }
      if (
        typeof gear.hubId !== 'string' ||
        typeof gear.hubName !== 'string' ||
        typeof gear.vendorUid !== 'string'
      ) {
        throw new HttpsError(
          'failed-precondition',
          'A cart listing is incomplete.',
        );
      }
      if (sharedHubId !== undefined && sharedHubId !== gear.hubId) {
        throw new HttpsError(
          'invalid-argument',
          'All cart items must use the same pickup hub.',
        );
      }
      sharedHubId = gear.hubId;
      const rawRate =
        billingUnit === 'daily' ? gear.dailyRate : gear.hourlyRate;
      if (
        typeof rawRate !== 'number' ||
        !Number.isFinite(rawRate) ||
        rawRate <= 0
      ) {
        throw new HttpsError(
          'failed-precondition',
          'A cart item has an invalid rental rate.',
        );
      }
      const rateCents = Math.round(rawRate * 100);
      if (
        !Number.isSafeInteger(rateCents * rentalUnits) ||
        !hasAvailableCapacity(startAt, endAt, slots, stockCount)
      ) {
        throw new HttpsError(
          'already-exists',
          'At least one cart item is no longer available for that pickup window.',
        );
      }
      const selectedAddOns = resolveSelectedAddOns(
        gear,
        items[index].addOnIds,
        billingUnit,
        rentalUnits,
      );
      transactionTotalCents +=
        rateCents * rentalUnits + selectedAddOns.totalCents;
      if (!Number.isSafeInteger(transactionTotalCents)) {
        throw new HttpsError('failed-precondition', 'The cart total is invalid.');
      }
      verified.push({
        gear,
        stockCount,
        rateCents,
        addOns: selectedAddOns.addOns,
        addOnsTotalCents: selectedAddOns.totalCents,
      });
    }
    totalCents = transactionTotalCents;

    const renter = renterSnapshot.data() ?? {};
    const displayName =
      renter.displayName ??
      request.auth!.token.name ??
      request.auth!.token.email ??
      'TrailGear renter';
    const photoUrl = renter.selfieUrl ?? request.auth!.token.picture ?? null;
    const serverTimestamp = FieldValue.serverTimestamp();
    for (let index = 0; index < items.length; index += 1) {
      const { gear, stockCount, rateCents, addOns, addOnsTotalCents } =
        verified[index];
      const bookingRef = bookingRefs[index];
      const itemTotalCents = rateCents * rentalUnits + addOnsTotalCents;
      const occupiedSlots = gear.occupiedSlots ?? [];
      transaction.update(gearRefs[index], {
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
        updatedAt: serverTimestamp,
      });
      transaction.create(bookingRef, {
        checkoutId: checkoutRef.id,
        gearId: items[index].gearId,
        gearName: typeof gear.name === 'string' ? gear.name : 'Gear',
        hubId: gear.hubId,
        hubName: gear.hubName,
        vendorUid: gear.vendorUid,
        renterUid: request.auth!.uid,
        renterName:
          typeof displayName === 'string' ? displayName : 'TrailGear renter',
        ...(typeof photoUrl === 'string' ? { renterPhotoUrl: photoUrl } : {}),
        rentalHours,
        rentalUnits,
        billingUnit,
        agreedRate: rateCents / 100,
        hourlyRate: billingUnit === 'hourly' ? rateCents / 100 : gear.hourlyRate,
        dailyRate: billingUnit === 'daily' ? rateCents / 100 : gear.dailyRate,
        addOns,
        addOnsTotal: addOnsTotalCents / 100,
        totalAmount: itemTotalCents / 100,
        currency: 'php',
        startAt: Timestamp.fromDate(startAt),
        endAt: Timestamp.fromDate(endAt),
        status: 'pending',
        createdAt: serverTimestamp,
        serverTimestamp,
      });
    }
    transaction.create(checkoutRef, {
      renterUid: request.auth!.uid,
      bookingIds: bookingRefs.map((reference) => reference.id),
      hubId: sharedHubId,
      billingUnit,
      rentalUnits,
      totalAmount: totalCents / 100,
      currency: 'php',
      status: 'pending',
      createdAt: serverTimestamp,
      updatedAt: serverTimestamp,
    });
  });

  return {
    checkoutId: checkoutRef.id,
    bookingIds: bookingRefs.map((reference) => reference.id),
    totalAmount: totalCents / 100,
  };
});
