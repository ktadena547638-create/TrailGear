import { getApps, initializeApp } from 'firebase-admin/app';
import { getFirestore, Timestamp } from 'firebase-admin/firestore';
import { HttpsError, onCall } from 'firebase-functions/v2/https';

if (getApps().length === 0) initializeApp();
const db = getFirestore();

export const getAdminDashboard = onCall(async (request) => {
  if (!request.auth) {
    throw new HttpsError('unauthenticated', 'Sign in is required.');
  }
  if (request.auth.token.role !== 'admin') {
    throw new HttpsError('permission-denied', 'Admin access is required.');
  }
  const periodDays = request.data?.periodDays ?? 30;
  if (![7, 30, 90, 365].includes(periodDays)) {
    throw new HttpsError('invalid-argument', 'Choose a supported reporting period.');
  }

  const cutoff = Timestamp.fromMillis(
    Date.now() - periodDays * 24 * 60 * 60 * 1000,
  );
  const [gearSnapshot, bookingSnapshot] = await Promise.all([
    db.collection('gear').get(),
    db.collection('bookings').where('returnedAt', '>=', cutoff).get(),
  ]);
  const gearById = new Map(
    gearSnapshot.docs.map((document) => [document.id, document.data()]),
  );
  const usage = new Map<string, number>();
  for (const booking of bookingSnapshot.docs) {
    const data = booking.data();
    if (data.status !== 'returned' || typeof data.gearId !== 'string') continue;
    usage.set(data.gearId, (usage.get(data.gearId) ?? 0) + 1);
  }

  const allGear = [...gearById.entries()].map(([gearId, gear]) => ({
    gearId,
    name: typeof gear.name === 'string' ? gear.name : 'Gear',
    completedRentals: usage.get(gearId) ?? 0,
  }));
  const rentalCount = [...usage.values()].reduce((total, count) => total + count, 0);
  const mostUsed = rentalCount === 0
    ? []
    : allGear
        .filter((item) => item.completedRentals > 0)
        .filter(
          (item) =>
            item.completedRentals ===
            Math.max(...allGear.map((candidate) => candidate.completedRentals)),
        );
  const leastUsed = rentalCount === 0
    ? []
    : allGear.filter(
        (item) =>
          item.completedRentals ===
          Math.min(...allGear.map((candidate) => candidate.completedRentals)),
      );
  const conditions = {
    good: 0,
    fairWorn: 0,
    damaged: 0,
    underRepair: 0,
    retired: 0,
  };
  for (const gear of gearById.values()) {
    switch (gear.condition ?? 'good') {
      case 'good':
        conditions.good += 1;
        break;
      case 'fair_worn':
        conditions.fairWorn += 1;
        break;
      case 'damaged':
        if (gear.underRepair === true) conditions.underRepair += 1;
        else conditions.damaged += 1;
        break;
      case 'retired':
        conditions.retired += 1;
        break;
      default:
        break;
    }
  }
  return {
    periodDays,
    completedRentals: rentalCount,
    mostUsed,
    leastUsed,
    conditions,
  };
});
