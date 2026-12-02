import { FieldValue } from 'firebase-admin/firestore';

type ReceiptBooking = Record<string, unknown>;

function amount(value: unknown): number {
  return typeof value === 'number' && Number.isFinite(value) ? value : 0;
}

export function paymentReceipt(
  bookingId: string,
  booking: ReceiptBooking,
): ReceiptBooking {
  const bookingTotal = amount(booking.totalAmount);
  const addOnTotal = amount(booking.addOnsTotal);
  const rentalTotal = Math.max(0, bookingTotal - addOnTotal);
  const rate = amount(booking.agreedRate) || amount(booking.hourlyRate);
  const rentalUnits = amount(booking.rentalUnits) || amount(booking.rentalHours);
  const unit = booking.billingUnit === 'daily' ? 'day' : 'hour';
  const addOns = Array.isArray(booking.addOns) ? booking.addOns : [];
  const addOnItems = addOns.map((addOn) => {
    const addOnRate = amount(
      booking.billingUnit === 'daily' ? addOn.dailyRate : addOn.hourlyRate,
    );
    return {
      description: `${String(addOn.name ?? 'Optional add-on')} (${unit})`,
      quantity: rentalUnits,
      unitPrice: addOnRate,
      amount: Math.round(addOnRate * 100) * rentalUnits / 100,
    };
  });
  return {
    type: 'payment',
    bookingId,
    renterUid: booking.renterUid,
    vendorUid: booking.vendorUid,
    gearName: booking.gearName,
    hubName: booking.hubName,
    currency: booking.currency ?? 'php',
    billingUnit: booking.billingUnit ?? 'hourly',
    rentalUnits,
    agreedRate: rate,
    startAt: booking.startAt,
    endAt: booking.endAt,
    noMoneyMoved: process.env.FUNCTIONS_EMULATOR === 'true',
    paymentStatus:
      process.env.FUNCTIONS_EMULATOR === 'true' ? 'simulated' : 'paid',
    items: [
      {
        description:
          process.env.FUNCTIONS_EMULATOR === 'true'
            ? `Local simulated rental (${unit}; no money moved)`
            : `${String(booking.gearName ?? 'Gear')} rental (${unit})`,
        quantity: rentalUnits,
        unitPrice: rate,
        amount: rentalTotal,
      },
      ...addOnItems,
    ],
    subtotal: bookingTotal,
    lateFee: 0,
    total: bookingTotal,
    createdAt: FieldValue.serverTimestamp(),
  };
}

export function returnReceipt(
  bookingId: string,
  booking: ReceiptBooking,
  lateFeeAmount: number,
  lateFeeStatus: string,
): ReceiptBooking {
  const bookingTotal = amount(booking.totalAmount);
  const addOnTotal = amount(booking.addOnsTotal);
  const rentalTotal = Math.max(0, bookingTotal - addOnTotal);
  const rate = amount(booking.agreedRate) || amount(booking.hourlyRate);
  const rentalUnits = amount(booking.rentalUnits) || amount(booking.rentalHours);
  const unit = booking.billingUnit === 'daily' ? 'day' : 'hour';
  const addOns = Array.isArray(booking.addOns) ? booking.addOns : [];
  const addOnItems = addOns.map((addOn) => {
    const addOnRate = amount(
      booking.billingUnit === 'daily' ? addOn.dailyRate : addOn.hourlyRate,
    );
    return {
      description: `${String(addOn.name ?? 'Optional add-on')} (${unit})`,
      quantity: rentalUnits,
      unitPrice: addOnRate,
      amount: Math.round(addOnRate * 100) * rentalUnits / 100,
    };
  });
  return {
    type: 'return',
    bookingId,
    renterUid: booking.renterUid,
    vendorUid: booking.vendorUid,
    gearName: booking.gearName,
    hubName: booking.hubName,
    currency: booking.currency ?? 'php',
    billingUnit: booking.billingUnit ?? 'hourly',
    rentalUnits,
    agreedRate: rate,
    startAt: booking.startAt,
    endAt: booking.endAt,
    items: [
      {
        description: `${String(booking.gearName ?? 'Gear')} rental (${unit})`,
        quantity: rentalUnits,
        unitPrice: rate,
        amount: rentalTotal,
      },
      ...addOnItems,
      ...(lateFeeAmount > 0
        ? [
            {
              description: `Late return fee (${lateFeeStatus})`,
              quantity: 1,
              unitPrice: lateFeeAmount,
              amount: lateFeeAmount,
            },
          ]
        : []),
    ],
    subtotal: bookingTotal,
    lateFee: lateFeeAmount,
    lateFeeStatus,
    total: bookingTotal + lateFeeAmount,
    createdAt: FieldValue.serverTimestamp(),
  };
}
