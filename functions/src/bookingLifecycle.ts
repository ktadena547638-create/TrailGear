import { HttpsError } from 'firebase-functions/v2/https';

export type BookingLifecycleStatus =
  | 'pending'
  | 'paid'
  | 'active'
  | 'returned'
  | 'expired'
  | 'payment_failed';

const transitions: Record<BookingLifecycleStatus, BookingLifecycleStatus[]> = {
  pending: ['paid', 'expired', 'payment_failed'],
  paid: ['active'],
  active: ['returned'],
  returned: [],
  expired: [],
  payment_failed: [],
};

export function transitionBookingStatus(
  current: BookingLifecycleStatus,
  next: BookingLifecycleStatus,
): BookingLifecycleStatus {
  if (current === next) return current;
  if (transitions[current].includes(next)) return next;
  throw new HttpsError(
    'failed-precondition',
    `Cannot transition a ${current} booking to ${next}.`,
  );
}

type SlotData = {
  status?: string;
  startAt?: { toDate?: () => Date } | Date;
  endAt?: { toDate?: () => Date } | Date;
};

function slotDate(value: SlotData['startAt']): Date {
  const date =
    value instanceof Date
      ? value
      : typeof value?.toDate === 'function'
        ? value.toDate()
        : null;
  if (!(date instanceof Date) || !Number.isFinite(date.getTime())) {
    throw new HttpsError(
      'failed-precondition',
      'Gear availability contains an invalid time.',
    );
  }
  return date;
}

function activeSlots(slots: unknown): SlotData[] {
  if (!Array.isArray(slots)) {
    throw new HttpsError('failed-precondition', 'Gear availability is missing.');
  }
  return slots.filter(
    (slot): slot is SlotData =>
      typeof slot === 'object' &&
      slot !== null &&
      ['pending', 'paid', 'active'].includes(
        (slot as SlotData).status ?? '',
      ),
  );
}

export function hasOverlappingBooking(
  startAt: Date,
  endAt: Date,
  slots: unknown,
): boolean {
  return activeSlots(slots).some((slot) => {
    const occupiedStart = slotDate(slot.startAt);
    const occupiedEnd = slotDate(slot.endAt);
    return startAt < occupiedEnd && endAt > occupiedStart;
  });
}

export function hasAvailableCapacity(
  startAt: Date,
  endAt: Date,
  slots: unknown,
  capacity: number,
): boolean {
  if (!Number.isInteger(capacity) || capacity < 1) return false;
  const events: { time: number; delta: number }[] = [];
  for (const slot of activeSlots(slots)) {
    const occupiedStart = slotDate(slot.startAt);
    const occupiedEnd = slotDate(slot.endAt);
    if (startAt >= occupiedEnd || endAt <= occupiedStart) continue;
    events.push(
      { time: Math.max(startAt.getTime(), occupiedStart.getTime()), delta: 1 },
      { time: Math.min(endAt.getTime(), occupiedEnd.getTime()), delta: -1 },
    );
  }
  events.sort(
    (left, right) => left.time - right.time || left.delta - right.delta,
  );
  let concurrent = 1;
  let maximum = concurrent;
  for (const event of events) {
    concurrent += event.delta;
    maximum = Math.max(maximum, concurrent);
  }
  return maximum <= capacity;
}

export function bookingCapacity(
  stockCount: unknown,
  stockCapacity: unknown,
  slots: unknown,
): number {
  const occupied = activeSlots(slots).length;
  if (typeof stockCapacity === 'number' && Number.isInteger(stockCapacity)) {
    return stockCapacity;
  }
  return typeof stockCount === 'number' && Number.isInteger(stockCount)
    ? stockCount + occupied
    : 0;
}
