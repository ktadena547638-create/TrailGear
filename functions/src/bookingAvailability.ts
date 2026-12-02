import { Timestamp } from 'firebase-admin/firestore';
import { HttpsError } from 'firebase-functions/v2/https';

type BookingSlotStatus = 'pending' | 'paid' | 'active';

interface BookingSlot {
  bookingId: string;
  startAt: unknown;
  endAt: unknown;
  status: string;
}

export function updateBookingSlotStatus(
  slots: unknown,
  bookingId: string,
  status: BookingSlotStatus,
): BookingSlot[] {
  if (!Array.isArray(slots)) {
    throw new HttpsError('failed-precondition', 'Gear availability is missing.');
  }
  let updated = false;
  const next = slots.map((slot) => {
    if (
      typeof slot !== 'object' ||
      slot === null ||
      (slot as BookingSlot).bookingId !== bookingId
    ) {
      return slot as BookingSlot;
    }
    updated = true;
    return { ...(slot as BookingSlot), status };
  });
  if (!updated) {
    throw new HttpsError('failed-precondition', 'The booking slot is missing.');
  }
  return next;
}

export function removeBookingSlot(
  slots: unknown,
  bookingId: string,
): BookingSlot[] {
  if (!Array.isArray(slots)) {
    throw new HttpsError('failed-precondition', 'Gear availability is missing.');
  }
  return slots.filter(
    (slot) =>
      typeof slot !== 'object' ||
      slot === null ||
      (slot as BookingSlot).bookingId !== bookingId,
  ) as BookingSlot[];
}

export function updateBookingSlotTimes(
  slots: unknown,
  bookingId: string,
  startAt: Date,
  endAt: Date,
): BookingSlot[] {
  if (!Array.isArray(slots)) {
    throw new HttpsError('failed-precondition', 'Gear availability is missing.');
  }
  let updated = false;
  const next = slots.map((slot) => {
    if (
      typeof slot !== 'object' ||
      slot === null ||
      (slot as BookingSlot).bookingId !== bookingId
    ) {
      return slot as BookingSlot;
    }
    updated = true;
    return {
      ...(slot as BookingSlot),
      startAt: Timestamp.fromDate(startAt),
      endAt: Timestamp.fromDate(endAt),
    };
  });
  if (!updated) {
    throw new HttpsError('failed-precondition', 'The booking slot is missing.');
  }
  return next;
}
