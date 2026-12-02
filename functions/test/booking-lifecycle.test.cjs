const assert = require('node:assert/strict');
const test = require('node:test');
const {
  bookingCapacity,
  hasAvailableCapacity,
  hasOverlappingBooking,
  transitionBookingStatus,
} = require('../lib/bookingLifecycle.js');
const {
  simulateEmulatorPayment,
} = require('../lib/simulateEmulatorPayment.js');
const {
  resolveSelectedAddOns,
} = require('../lib/bookingAddOns.js');

test('payment, handover, return, and expiry follow the allowed lifecycle', () => {
  assert.equal(transitionBookingStatus('pending', 'paid'), 'paid');
  assert.equal(transitionBookingStatus('paid', 'active'), 'active');
  assert.equal(transitionBookingStatus('active', 'returned'), 'returned');
  assert.equal(transitionBookingStatus('pending', 'expired'), 'expired');
});

test('repeating a completed lifecycle transition is safe', () => {
  for (const status of ['pending', 'paid', 'active', 'returned', 'expired']) {
    assert.equal(transitionBookingStatus(status, status), status);
  }
  assert.equal(transitionBookingStatus('payment_failed', 'payment_failed'), 'payment_failed');
  assert.equal(transitionBookingStatus('paid', 'paid'), 'paid');
  assert.equal(transitionBookingStatus('active', 'active'), 'active');
  assert.equal(transitionBookingStatus('returned', 'returned'), 'returned');
  assert.equal(transitionBookingStatus('expired', 'expired'), 'expired');
});

test('invalid payment, handover, return, and expiry transitions are rejected', () => {
  for (const [current, next] of [
    ['expired', 'paid'],
    ['pending', 'active'],
    ['paid', 'returned'],
    ['returned', 'active'],
    ['expired', 'returned'],
    ['payment_failed', 'paid'],
    ['payment_failed', 'returned'],
  ]) {
    assert.throws(
      () => transitionBookingStatus(current, next),
      (error) => error.code === 'failed-precondition',
    );
  }
});

test('simulated payment fails closed outside the demo Functions emulator', async () => {
  const previousFunctionsEmulator = process.env.FUNCTIONS_EMULATOR;
  const previousProject = process.env.GCLOUD_PROJECT;
  delete process.env.FUNCTIONS_EMULATOR;
  delete process.env.GCLOUD_PROJECT;
  try {
    await assert.rejects(
      simulateEmulatorPayment.run({ auth: null, data: { bookingId: 'test' } }),
      (error) => error.code === 'failed-precondition',
    );
  } finally {
    if (previousFunctionsEmulator === undefined) {
      delete process.env.FUNCTIONS_EMULATOR;
    } else {
      process.env.FUNCTIONS_EMULATOR = previousFunctionsEmulator;
    }
    if (previousProject === undefined) {
      delete process.env.GCLOUD_PROJECT;
    } else {
      process.env.GCLOUD_PROJECT = previousProject;
    }
  }
});

test('overlap detection protects active reservations but allows boundary handoff', () => {
  const start = new Date('2026-12-10T10:00:00Z');
  const end = new Date('2026-12-10T12:00:00Z');
  const slot = {
    startAt: new Date('2026-12-10T08:00:00Z'),
    endAt: new Date('2026-12-10T10:00:00Z'),
    status: 'paid',
  };
  assert.equal(hasOverlappingBooking(start, end, [slot]), false);
  assert.equal(
    hasOverlappingBooking(start, end, [
      { ...slot, endAt: new Date('2026-12-10T10:01:00Z') },
    ]),
    true,
  );
  assert.equal(
    hasOverlappingBooking(start, end, [{ ...slot, status: 'expired' }]),
    false,
  );
});

test('capacity counts simultaneous overlap rather than consuming stock across dates', () => {
  const start = new Date('2026-12-10T08:00:00Z');
  const end = new Date('2026-12-10T12:00:00Z');
  const slots = [
    {
      startAt: new Date('2026-12-10T08:00:00Z'),
      endAt: new Date('2026-12-10T10:00:00Z'),
      status: 'paid',
    },
    {
      startAt: new Date('2026-12-10T10:00:00Z'),
      endAt: new Date('2026-12-10T12:00:00Z'),
      status: 'active',
    },
  ];
  assert.equal(hasAvailableCapacity(start, end, slots, 1), false);
  assert.equal(hasAvailableCapacity(start, end, slots, 2), true);
  assert.equal(bookingCapacity(3, undefined, slots), 5);
  assert.equal(bookingCapacity(3, 4, slots), 4);
});

test('availability ignores cancelled slots and keeps exact boundary handoffs', () => {
  const start = new Date('2026-12-10T10:00:00Z');
  const end = new Date('2026-12-10T11:00:00Z');
  assert.equal(
    hasAvailableCapacity(
      start,
      end,
      [
        {
          startAt: new Date('2026-12-10T08:00:00Z'),
          endAt: start,
          status: 'paid',
        },
        {
          startAt: start,
          endAt: end,
          status: 'cancelled',
        },
      ],
      1,
    ),
    true,
  );
});

test('selected add-ons are matched to vendor pricing and billing units', () => {
  const gear = {
    addOns: [
      {
        id: 'helmet',
        name: 'Helmet rental',
        hourlyRate: 25,
        dailyRate: 100,
      },
    ],
  };
  assert.deepEqual(
    resolveSelectedAddOns(gear, ['helmet'], 'daily', 2),
    {
      addOns: gear.addOns,
      totalCents: 20000,
    },
  );
  assert.throws(
    () => resolveSelectedAddOns(gear, ['unknown'], 'hourly', 1),
    (error) => error.code === 'invalid-argument',
  );
  assert.throws(
    () => resolveSelectedAddOns(gear, ['helmet', 'helmet'], 'hourly', 1),
    (error) => error.code === 'invalid-argument',
  );
});
