import { HttpsError, onCall } from 'firebase-functions/v2/https';

export const getServerTime = onCall(async (request) => {
  if (!request.auth) {
    throw new HttpsError('unauthenticated', 'Sign in is required.');
  }
  return { serverTimeMillis: Date.now() };
});
