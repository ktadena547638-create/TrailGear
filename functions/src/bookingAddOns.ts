import { HttpsError } from 'firebase-functions/v2/https';

export interface SelectedAddOn {
  id: string;
  name: string;
  hourlyRate: number;
  dailyRate: number;
}

export function resolveSelectedAddOns(
  gear: FirebaseFirestore.DocumentData,
  requestedIds: unknown,
  billingUnit: 'hourly' | 'daily',
  rentalUnits: number,
): { addOns: SelectedAddOn[]; totalCents: number } {
  if (
    requestedIds !== undefined &&
    (!Array.isArray(requestedIds) ||
      requestedIds.some((id) => typeof id !== 'string'))
  ) {
    throw new HttpsError('invalid-argument', 'The selected add-ons are invalid.');
  }
  const ids = (requestedIds ?? []) as string[];
  if (new Set(ids).size !== ids.length) {
    throw new HttpsError('invalid-argument', 'An add-on cannot be selected twice.');
  }

  const configured = gear.addOns ?? [];
  if (!Array.isArray(configured) || configured.length > 10) {
    throw new HttpsError(
      'failed-precondition',
      'This gear listing has invalid add-on options.',
    );
  }
  const byId = new Map<string, SelectedAddOn>();
  for (const raw of configured) {
    if (
      typeof raw !== 'object' ||
      raw === null ||
      typeof raw.id !== 'string' ||
      raw.id.trim().length === 0 ||
      typeof raw.name !== 'string' ||
      raw.name.trim().length === 0 ||
      typeof raw.hourlyRate !== 'number' ||
      !Number.isFinite(raw.hourlyRate) ||
      raw.hourlyRate < 0 ||
      typeof raw.dailyRate !== 'number' ||
      !Number.isFinite(raw.dailyRate) ||
      raw.dailyRate < 0 ||
      byId.has(raw.id)
    ) {
      throw new HttpsError(
        'failed-precondition',
        'This gear listing has invalid add-on pricing.',
      );
    }
    byId.set(raw.id, {
      id: raw.id,
      name: raw.name.trim(),
      hourlyRate: raw.hourlyRate,
      dailyRate: raw.dailyRate,
    });
  }
  const addOns = ids.map((id) => {
    const addOn = byId.get(id);
    if (!addOn) {
      throw new HttpsError(
        'invalid-argument',
        'A selected add-on is no longer available.',
      );
    }
    return addOn;
  });
  const rateKey = billingUnit === 'daily' ? 'dailyRate' : 'hourlyRate';
  const unitCents = addOns.reduce(
    (total, addOn) => total + Math.round(addOn[rateKey] * 100),
    0,
  );
  const totalCents = unitCents * rentalUnits;
  if (!Number.isSafeInteger(totalCents)) {
    throw new HttpsError('failed-precondition', 'The add-on total is invalid.');
  }
  return { addOns, totalCents };
}
