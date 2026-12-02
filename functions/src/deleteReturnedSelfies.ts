import { getApps, initializeApp } from 'firebase-admin/app';
import { getFirestore, Timestamp } from 'firebase-admin/firestore';
import { logger } from 'firebase-functions';
import { onSchedule } from 'firebase-functions/v2/scheduler';
import {
  cloudinaryApiSecret,
  deleteCloudinarySelfie,
  selfiePublicId,
} from './selfies.js';

if (getApps().length === 0) initializeApp();
const db = getFirestore();

export const deleteReturnedSelfies = onSchedule(
  {
    schedule: 'every 1 minutes',
    timeZone: 'UTC',
    secrets: [cloudinaryApiSecret],
  },
  async () => {
    const now = Timestamp.now();
    const due = await db
      .collection('users')
      .where('selfieDeleteAt', '<=', now)
      .limit(200)
      .get();
    for (const candidate of due.docs) {
      const profile = candidate.data();
      const scheduledAt = profile.selfieDeleteAt as Timestamp | undefined;
      if (!scheduledAt || scheduledAt.toMillis() > now.toMillis()) continue;
      if (
        typeof profile.selfieUrl === 'string' &&
        profile.selfieUrl.startsWith('data:image/jpeg;base64,')
      ) {
        await candidate.ref.update({
          selfieUrl: null,
          selfieDeleteAt: null,
          selfieDeletedAt: Timestamp.now(),
        });
        continue;
      }
      if (process.env.FUNCTIONS_EMULATOR === 'true') {
        await candidate.ref.update({
          selfieUrl: null,
          selfiePublicId: null,
          selfieDeleteAt: null,
          selfieDeletedAt: Timestamp.now(),
        });
        continue;
      }
      const expectedPublicId = selfiePublicId(candidate.id);
      if (profile.selfiePublicId !== expectedPublicId) {
        logger.warn(
          'Skipping selfie cleanup because the profile has no matching Cloudinary public ID.',
        );
        await candidate.ref.update({ selfieDeleteAt: null });
        continue;
      }
      await deleteCloudinarySelfie(candidate.id, expectedPublicId);
      await candidate.ref.update({
        selfieUrl: null,
        selfiePublicId: null,
        selfieDeleteAt: null,
        selfieDeletedAt: Timestamp.now(),
      });
    }
  },
);
