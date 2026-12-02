import { getApps, initializeApp } from 'firebase-admin/app';
import { FieldValue, getFirestore } from 'firebase-admin/firestore';
import { HttpsError, onCall } from 'firebase-functions/v2/https';

if (getApps().length === 0) initializeApp();
const db = getFirestore();

export const deleteGear = onCall(async (request) => {
  if (!request.auth) {
    throw new HttpsError('unauthenticated', 'Sign in is required.');
  }
  if (request.auth.token.role !== 'vendor') {
    throw new HttpsError('permission-denied', 'Vendor access is required.');
  }
  const gearId = request.data?.gearId;
  if (typeof gearId !== 'string' || gearId.length === 0) {
    throw new HttpsError('invalid-argument', 'A gear ID is required.');
  }
  const gearRef = db.collection('gear').doc(gearId);
  await db.runTransaction(async (transaction) => {
    const gearSnapshot = await transaction.get(gearRef);
    if (!gearSnapshot.exists) {
      throw new HttpsError('not-found', 'This gear listing no longer exists.');
    }
    if (gearSnapshot.data()!.vendorUid !== request.auth!.uid) {
      throw new HttpsError('permission-denied', 'This gear belongs to another vendor.');
    }
    transaction.update(gearRef, {
      condition: 'retired',
      rentable: false,
      paused: true,
      retiredAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });
  });
  return { retired: true };
});
