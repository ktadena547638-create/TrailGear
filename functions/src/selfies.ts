import { createHash } from 'node:crypto';
import { HttpsError, onCall } from 'firebase-functions/v2/https';
import { defineSecret, defineString } from 'firebase-functions/params';

export const cloudinaryCloudName = defineString('CLOUDINARY_CLOUD_NAME');
export const cloudinaryApiKey = defineString('CLOUDINARY_API_KEY');
export const cloudinaryApiSecret = defineSecret('CLOUDINARY_API_SECRET');

const selfieUploadPreset = 'trailgear_selfie_signed_v1';

export function selfiePublicId(uid: string): string {
  return `trailgear/selfies/${uid}/profile`;
}

function signedParameters(
  parameters: Record<string, string>,
  apiSecret: string,
): string {
  const canonical = Object.entries(parameters)
    .sort(([left], [right]) => (left < right ? -1 : left > right ? 1 : 0))
    .map(([key, value]) => `${key}=${value}`)
    .join('&');
  return createHash('sha1')
    .update(`${canonical}${apiSecret}`)
    .digest('hex');
}

function validatedCloudName(): string {
  const name = cloudinaryCloudName.value();
  if (!/^[a-z0-9-]+$/.test(name)) {
    throw new HttpsError(
      'failed-precondition',
      'Cloudinary cloud name is not configured.',
    );
  }
  return name;
}

function validatedApiKey(): string {
  const key = cloudinaryApiKey.value();
  if (!key) {
    throw new HttpsError(
      'failed-precondition',
      'Cloudinary API key is not configured.',
    );
  }
  return key;
}

export async function deleteCloudinarySelfie(
  uid: string,
  publicId: string,
): Promise<void> {
  const expectedPublicId = selfiePublicId(uid);
  if (publicId !== expectedPublicId) {
    throw new Error('The stored selfie public ID does not match its owner.');
  }

  const timestamp = Math.floor(Date.now() / 1000).toString();
  const parameters = {
    invalidate: 'true',
    public_id: expectedPublicId,
    timestamp,
  };
  const signature = signedParameters(parameters, cloudinaryApiSecret.value());
  const body = new URLSearchParams({
    ...parameters,
    api_key: validatedApiKey(),
    signature,
  });
  const response = await fetch(
    `https://api.cloudinary.com/v1_1/${validatedCloudName()}/image/destroy`,
    {
      method: 'POST',
      headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
      body,
    },
  );
  if (!response.ok) {
    throw new Error(`Cloudinary selfie deletion failed (HTTP ${response.status}).`);
  }

  const result: unknown = await response.json();
  if (
    typeof result !== 'object' ||
    result === null ||
    !('result' in result) ||
    (result.result !== 'ok' && result.result !== 'not found')
  ) {
    throw new Error('Cloudinary did not confirm selfie deletion.');
  }
}

export const createSelfieUploadSignature = onCall(
  { secrets: [cloudinaryApiSecret] },
  async (request) => {
    if (process.env.FUNCTIONS_EMULATOR === 'true') {
      throw new HttpsError(
        'failed-precondition',
        'Local profiles store JPEG selfies directly in Firestore.',
      );
    }
    if (!request.auth) {
      throw new HttpsError('unauthenticated', 'Sign in is required.');
    }

    const timestamp = Math.floor(Date.now() / 1000).toString();
    const publicId = selfiePublicId(request.auth.uid);
    const parameters = {
      overwrite: 'true',
      public_id: publicId,
      timestamp,
      upload_preset: selfieUploadPreset,
    };

    return {
      apiKey: validatedApiKey(),
      cloudName: validatedCloudName(),
      publicId,
      signature: signedParameters(parameters, cloudinaryApiSecret.value()),
      timestamp: Number(timestamp),
      uploadPreset: selfieUploadPreset,
    };
  },
);

export const deleteOwnSelfie = onCall(
  { secrets: [cloudinaryApiSecret] },
  async (request) => {
    if (process.env.FUNCTIONS_EMULATOR === 'true') {
      throw new HttpsError(
        'failed-precondition',
        'Local profile images are deleted from Firestore.',
      );
    }
    if (!request.auth) {
      throw new HttpsError('unauthenticated', 'Sign in is required.');
    }
    await deleteCloudinarySelfie(
      request.auth.uid,
      selfiePublicId(request.auth.uid),
    );
    return { deleted: true };
  },
);
