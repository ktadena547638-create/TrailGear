const assert = require('node:assert/strict');
const { after, before, test } = require('node:test');
const fs = require('node:fs');
const path = require('node:path');
const {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} = require('@firebase/rules-unit-testing');
const {
  connectFirestoreEmulator,
  collection,
  doc,
  getFirestore,
  getDoc,
  getDocs,
  query,
  serverTimestamp,
  setDoc,
  Timestamp,
  updateDoc,
  where,
} = require('firebase/firestore');
const { deleteApp, initializeApp } = require('firebase/app');
const {
  connectAuthEmulator,
  createUserWithEmailAndPassword,
  getAuth,
  signInWithEmailAndPassword,
} = require('firebase/auth');
const {
  connectFunctionsEmulator,
  getFunctions,
  httpsCallable,
} = require('firebase/functions');
const {
  expireUnpaidBookings,
} = require('../lib/expireUnpaidBookings.js');

const projectId = 'demo-trailgear';
const demoPassword = 'TrailGearDemo!2026';
const firestoreEndpoint =
  process.env.FIRESTORE_EMULATOR_HOST || '127.0.0.1:8080';
const authEndpoint =
  process.env.FIREBASE_AUTH_EMULATOR_HOST || '127.0.0.1:9099';
const functionsEndpoint =
  process.env.FUNCTIONS_EMULATOR_HOST ||
  `127.0.0.1:${process.env.TRAILGEAR_FUNCTIONS_EMULATOR_PORT || 5001}`;
const firestoreUrl = new URL(`http://${firestoreEndpoint}`);
const authUrl = new URL(`http://${authEndpoint}`);
const functionsUrl = new URL(`http://${functionsEndpoint}`);
let rulesEnvironment;
let renterApp;
let secondRenterApp;
let vendorApp;
let adminApp;

before(async () => {
  rulesEnvironment = await initializeTestEnvironment({
    projectId,
    firestore: {
      host: firestoreUrl.hostname,
      port: Number(firestoreUrl.port),
      rules: fs.readFileSync(
        path.resolve(__dirname, '../../firestore.rules'),
        'utf8',
      ),
    },
  });
  renterApp = initializeApp(
    { projectId, apiKey: 'demo-api-key' },
    'demo-renter',
  );
  secondRenterApp = initializeApp(
    { projectId, apiKey: 'demo-api-key' },
    'demo-second-renter',
  );
  vendorApp = initializeApp(
    { projectId, apiKey: 'demo-api-key' },
    'demo-vendor',
  );
  adminApp = initializeApp(
    { projectId, apiKey: 'demo-api-key' },
    'demo-admin',
  );
  for (const app of [renterApp, secondRenterApp, vendorApp, adminApp]) {
    connectAuthEmulator(getAuth(app), authUrl.toString().replace(/\/$/, ''));
    connectFirestoreEmulator(
      getFirestore(app),
      firestoreUrl.hostname,
      Number(firestoreUrl.port),
    );
    connectFunctionsEmulator(
      getFunctions(app),
      functionsUrl.hostname,
      Number(functionsUrl.port),
    );
  }
  await signInWithEmailAndPassword(
    getAuth(renterApp),
    'renter@trailgear.demo',
    demoPassword,
  );
  await signInWithEmailAndPassword(
    getAuth(adminApp),
    'admin@trailgear.demo',
    demoPassword,
  );
  await signInWithEmailAndPassword(
    getAuth(vendorApp),
    'vendor@trailgear.demo',
    demoPassword,
  );
  const adminClaims = await getAuth(adminApp).currentUser.getIdTokenResult(true);
  const vendorClaims = await getAuth(vendorApp).currentUser.getIdTokenResult(true);
  assert.equal(adminClaims.claims.role, 'admin');
  assert.equal(vendorClaims.claims.role, 'vendor');
  assert.equal(vendorClaims.claims.admin, undefined);
  await createUserWithEmailAndPassword(
    getAuth(secondRenterApp),
    `concurrency-${Date.now()}@trailgear.demo`,
    demoPassword,
  );
  await rulesEnvironment.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();
    await Promise.all([
      setDoc(doc(db, 'users', 'renter-1'), {
        uid: 'renter-1',
        role: 'renter',
      }),
      setDoc(doc(db, 'users', 'other-renter'), {
        uid: 'other-renter',
        role: 'renter',
      }),
      setDoc(doc(db, 'gear', 'private-availability'), {
        name: 'Demo Bike',
        vendorUid: 'vendor-1',
        stockCount: 1,
        hourlyRate: 100,
        dailyRate: 500,
        occupiedSlots: [
          {
            bookingId: 'private-booking',
            startAt: new Date('2026-12-10T08:00:00Z'),
            endAt: new Date('2026-12-10T10:00:00Z'),
            status: 'paid',
          },
        ],
      }),
      setDoc(doc(db, 'bookings', 'renter-booking'), {
        renterUid: 'renter-1',
        vendorUid: 'vendor-1',
        status: 'paid',
        paymentIntentId: 'test-only-payment-reference',
        totalAmount: 100,
      }),
      setDoc(doc(db, 'bookings', 'other-renter-booking'), {
        renterUid: 'other-renter',
        vendorUid: 'vendor-2',
        status: 'paid',
        paymentIntentId: 'test-only-payment-reference',
        totalAmount: 100,
      }),
      setDoc(doc(db, 'bookings', 'legacy-booking-without-renter-uid'), {
        vendorUid: 'vendor-2',
        status: 'paid',
      }),
      setDoc(doc(db, 'test_inbox', 'renter-receipt'), {
        renterUid: 'renter-1',
        vendorUid: 'vendor-1',
        bookingId: 'renter-booking',
      }),
      setDoc(doc(db, 'hubs', 'public-hub'), { name: 'Demo Hub' }),
    ]);
  });
});

after(async () => {
  if (rulesEnvironment) await rulesEnvironment.cleanup();
  for (const app of [renterApp, secondRenterApp, vendorApp, adminApp]) {
    if (app) await deleteApp(app);
  }
});

test('Firestore keeps booking visibility private to its renter and vendor', async () => {
  const renter = rulesEnvironment.authenticatedContext('renter-1', {
    role: 'renter',
  }).firestore();
  const otherRenter = rulesEnvironment
    .authenticatedContext('other-renter', { role: 'renter' })
    .firestore();
  const vendor = rulesEnvironment
    .authenticatedContext('vendor-1', { role: 'vendor' })
    .firestore();
  const otherVendor = rulesEnvironment
    .authenticatedContext('vendor-2', { role: 'vendor' })
    .firestore();

  await assertSucceeds(getDoc(doc(renter, 'hubs', 'public-hub')));
  const renterInbox = await assertSucceeds(
    getDocs(
      query(
        collection(renter, 'test_inbox'),
        where('renterUid', '==', 'renter-1'),
      ),
    ),
  );
  assert.equal(renterInbox.size, 1);
  const gearSnapshot = await assertSucceeds(
    getDoc(doc(renter, 'gear', 'private-availability')),
  );
  const gear = gearSnapshot.data();
  assert.equal(gear.occupiedSlots[0].status, 'paid');
  assert.equal('renterUid' in gear, false);
  assert.equal('paymentIntentId' in gear, false);

  await assertSucceeds(getDoc(doc(renter, 'bookings', 'renter-booking')));
  const renterBookings = await assertSucceeds(
    getDocs(
      query(
        collection(renter, 'bookings'),
        where('renterUid', '==', 'renter-1'),
      ),
    ),
  );
  const vendorBookings = await assertSucceeds(
    getDocs(
      query(
        collection(vendor, 'bookings'),
        where('vendorUid', '==', 'vendor-1'),
      ),
    ),
  );
  assert.deepEqual(
    renterBookings.docs.map((booking) => booking.id),
    ['renter-booking'],
  );
  assert.deepEqual(
    vendorBookings.docs.map((booking) => booking.id),
    ['renter-booking'],
  );
  await assertSucceeds(getDoc(doc(renter, 'test_inbox', 'renter-receipt')));
  await assertSucceeds(getDoc(doc(vendor, 'test_inbox', 'renter-receipt')));
  await assertFails(getDoc(doc(otherRenter, 'test_inbox', 'renter-receipt')));
  await assertFails(getDoc(doc(renter, 'bookings', 'other-renter-booking')));
  await assertFails(getDoc(doc(otherRenter, 'bookings', 'renter-booking')));
  await assertSucceeds(getDoc(doc(vendor, 'bookings', 'renter-booking')));
  await assertFails(getDoc(doc(vendor, 'bookings', 'other-renter-booking')));
  await assertFails(getDoc(doc(otherVendor, 'bookings', 'renter-booking')));
  await assertFails(getDoc(doc(renter, 'users', 'other-renter')));
});

test('clients cannot write bookings, payment state, inventory, or their own role', async () => {
  const renter = rulesEnvironment.authenticatedContext('renter-1', {
    role: 'renter',
  }).firestore();
  await assertFails(
    updateDoc(doc(renter, 'bookings', 'renter-booking'), {
      status: 'active',
    }),
  );
  await assertFails(
    setDoc(doc(renter, 'bookings', 'forged-booking'), {
      renterUid: 'renter-1',
      vendorUid: 'vendor-1',
      status: 'paid',
    }),
  );
  await assertFails(
    updateDoc(doc(renter, 'gear', 'private-availability'), {
      stockCount: 0,
      updatedAt: serverTimestamp(),
    }),
  );
  await assertFails(
    updateDoc(doc(renter, 'users', 'renter-1'), { role: 'vendor' }),
  );
  await assertSucceeds(
    setDoc(
      doc(renter, 'users', 'renter-1'),
      {
        uid: 'renter-1',
        email: 'renter@trailgear.test',
        displayName: 'TrailGear Renter',
        role: 'renter',
      },
      { merge: true },
    ),
  );
  await assertSucceeds(
    setDoc(
      doc(renter, 'users', 'renter-1'),
      {
        fcmToken: 'demo-fcm-token',
      },
      { merge: true },
    ),
  );
});

test('the reservation callable rejects overlaps and publishes no renter or payment data', async () => {
  const functions = getFunctions(renterApp);
  const reserve = httpsCallable(functions, 'reserveGear');
  const gearId = 'demo-race-bike';
  const startAtMillis = Date.now() + 48 * 60 * 60 * 1000;
  const created = await reserve({
    gearId,
    startAtMillis,
    rentalHours: 2,
  });
  const bookingId = created.data.bookingId;
  assert.equal(typeof bookingId, 'string');

  const db = getFirestore(renterApp);
  const booking = (await getDoc(doc(db, 'bookings', bookingId))).data();
  assert.equal(booking.status, 'pending');
  assert.equal(booking.renterUid, getAuth(renterApp).currentUser.uid);
  assert.equal('paymentIntentId' in booking, false);
  const gear = (
    await getDoc(doc(db, 'gear', gearId))
  ).data();
  assert.equal('renterUid' in gear, false);
  assert.equal('paymentIntentId' in gear, false);

  await assert.rejects(
    reserve({
      gearId,
      startAtMillis,
      rentalHours: 2,
    }),
    (error) => error.code === 'functions/already-exists',
  );

  const simulatePayment = httpsCallable(
    getFunctions(renterApp),
    'simulateEmulatorPayment',
  );
  await simulatePayment({ bookingId });
  await simulatePayment({ bookingId });
  assert.equal(
    (await getDoc(doc(db, 'bookings', bookingId))).data().status,
    'paid',
  );
  const paymentReceipt = await getDoc(
    doc(db, 'test_inbox', `${bookingId}_paid`),
  );
  assert.equal(paymentReceipt.data().type, 'payment');
  assert.equal(paymentReceipt.data().total, booking.totalAmount);

  const verifyHandover = httpsCallable(
    getFunctions(vendorApp),
    'verifyHandover',
  );
  const handoverRequest = {
    bookingId,
    renterUid: booking.renterUid,
    gearId: booking.gearId,
    duration: booking.rentalHours,
    serverTimestamp: booking.serverTimestamp.toDate().toISOString(),
  };
  await verifyHandover(handoverRequest);
  await verifyHandover(handoverRequest);
  assert.equal(
    (await getDoc(doc(db, 'bookings', bookingId))).data().status,
    'active',
  );

  await rulesEnvironment.withSecurityRulesDisabled(async (context) => {
    await updateDoc(doc(context.firestore(), 'bookings', bookingId), {
      activatedAt: Timestamp.fromMillis(
        Date.now() - (booking.rentalHours + 1) * 60 * 60 * 1000,
      ),
    });
  });

  const returnRental = httpsCallable(
    getFunctions(vendorApp),
    'processRentalReturn',
  );
  await returnRental({ bookingId });
  const returnedBooking = (
    await getDoc(doc(db, 'bookings', bookingId))
  ).data();
  const returnedGear = (
    await getDoc(doc(db, 'gear', gearId))
  ).data();
  assert.equal(returnedBooking.status, 'returned');
  assert.ok(returnedBooking.lateFeeAmount > 0);
  assert.equal(returnedBooking.lateFeeStatus, 'due');
  const returnReceipt = await getDoc(
    doc(db, 'test_inbox', `${bookingId}_returned`),
  );
  assert.equal(returnReceipt.data().type, 'return');
  assert.equal(returnReceipt.data().lateFee, returnedBooking.lateFeeAmount);
  assert.equal('lateFeePaymentIntentId' in returnedBooking, false);
  assert.equal(returnedGear.occupiedSlots.some((item) => item.bookingId === bookingId), false);
  const stockAfterFirstReturn = returnedGear.stockCount;
  await returnRental({ bookingId });
  assert.equal(
    (
      await getDoc(doc(db, 'gear', gearId))
    ).data().stockCount,
    stockAfterFirstReturn,
  );

  const submitReview = httpsCallable(getFunctions(renterApp), 'submitGearReview');
  const reviewCountBefore = returnedGear.reviewCount || 0;
  const ratingTotalBefore = returnedGear.ratingTotal || 0;
  await submitReview({
    bookingId,
    rating: 5,
    text: 'The gear was in great condition.',
  });
  const review = await getDoc(doc(db, 'reviews', bookingId));
  assert.equal(review.data().renterUid, getAuth(renterApp).currentUser.uid);
  assert.equal(review.data().gearId, booking.gearId);
  assert.equal(review.data().rating, 5);
  const reviewedGear = (
    await getDoc(doc(db, 'gear', booking.gearId))
  ).data();
  assert.equal(reviewedGear.reviewCount, reviewCountBefore + 1);
  assert.equal(reviewedGear.ratingTotal, ratingTotalBefore + 5);
  await submitReview({
    bookingId,
    rating: 4,
    text: 'Edited review.',
  });
  assert.equal(
    (await getDoc(doc(db, 'gear', booking.gearId))).data().reviewCount,
    reviewCountBefore + 1,
  );
  assert.equal((await getDoc(doc(db, 'reviews', bookingId))).data().rating, 4);
  await assert.rejects(
    httpsCallable(getFunctions(secondRenterApp), 'submitGearReview')({
      bookingId,
      rating: 1,
      text: 'Not my rental.',
    }),
    (error) => error.code === 'functions/permission-denied',
  );
});

test('a simulated payment failure releases stock and creates no payment receipt', async () => {
  const db = getFirestore(renterApp);
  const gearRef = doc(db, 'gear', 'demo-hiking-pack');
  const initialStock = (await getDoc(gearRef)).data().stockCount;
  const reserve = httpsCallable(getFunctions(renterApp), 'reserveGear');
  const result = await reserve({
    gearId: 'demo-hiking-pack',
    startAtMillis: Date.now() + 120 * 60 * 60 * 1000,
    rentalHours: 2,
  });

  test('cart reservations and simulated checkout are all-or-nothing', async () => {
    const db = getFirestore(renterApp);
    const reserve = httpsCallable(getFunctions(renterApp), 'reserveGear');
    const reserveCart = httpsCallable(getFunctions(renterApp), 'reserveCart');
    const simulatePayment = httpsCallable(
      getFunctions(renterApp),
      'simulateEmulatorPayment',
    );
    const conflictingStart = Date.now() + 220 * 60 * 60 * 1000;
    const held = await reserve({
      gearId: 'demo-race-bike',
      startAtMillis: conflictingStart,
      rentalHours: 2,
    });
    const mountainBikeRef = doc(db, 'gear', 'demo-mountain-bike');
    const bikeBeforeConflict = (await getDoc(mountainBikeRef)).data();
    await assert.rejects(
      reserveCart({
        items: [
          { gearId: 'demo-mountain-bike', addOnIds: ['helmet'] },
          { gearId: 'demo-race-bike' },
        ],
        startAtMillis: conflictingStart,
        billingUnit: 'hourly',
        rentalUnits: 2,
      }),
      (error) => error.code === 'functions/already-exists',
    );
    const bikeAfterConflict = (await getDoc(mountainBikeRef)).data();
    assert.deepEqual(
      bikeAfterConflict.occupiedSlots.map((slot) => slot.bookingId),
      bikeBeforeConflict.occupiedSlots.map((slot) => slot.bookingId),
    );
    await simulatePayment({
      bookingId: held.data.bookingId,
      succeeds: false,
    });

    const startAtMillis = Date.now() + 260 * 60 * 60 * 1000;
    const cart = await reserveCart({
      items: [
        { gearId: 'demo-mountain-bike', addOnIds: ['helmet'] },
        { gearId: 'demo-hiking-pack', addOnIds: ['trekking-poles'] },
      ],
      startAtMillis,
      billingUnit: 'daily',
      rentalUnits: 1,
    });
    assert.equal(cart.data.totalAmount, 1730);
    const pendingBookings = await Promise.all(
      cart.data.bookingIds.map((id) => getDoc(doc(db, 'bookings', id))),
    );
    assert.ok(pendingBookings.every((snapshot) => snapshot.data().status === 'pending'));
    assert.deepEqual(
      pendingBookings.map((snapshot) => snapshot.data().addOns[0].id),
      ['helmet', 'trekking-poles'],
    );

    await simulatePayment({
      checkoutId: cart.data.checkoutId,
      succeeds: false,
    });
    const failedBookings = await Promise.all(
      cart.data.bookingIds.map((id) => getDoc(doc(db, 'bookings', id))),
    );
    assert.ok(
      failedBookings.every((snapshot) => snapshot.data().status === 'payment_failed'),
    );
    for (const gearId of ['demo-mountain-bike', 'demo-hiking-pack']) {
      const gear = (await getDoc(doc(db, 'gear', gearId))).data();
      assert.ok(
        gear.occupiedSlots.every(
          (slot) => !cart.data.bookingIds.includes(slot.bookingId),
        ),
      );
    }
    for (const id of cart.data.bookingIds) {
      await rulesEnvironment.withSecurityRulesDisabled(async (context) => {
        assert.equal(
          (
            await getDoc(doc(context.firestore(), 'test_inbox', `${id}_paid`))
          ).exists(),
          false,
        );
      });
    }

    const retry = await reserveCart({
      items: [
        { gearId: 'demo-mountain-bike', addOnIds: ['helmet'] },
        { gearId: 'demo-hiking-pack', addOnIds: ['trekking-poles'] },
      ],
      startAtMillis,
      billingUnit: 'daily',
      rentalUnits: 1,
    });
    await simulatePayment({
      checkoutId: retry.data.checkoutId,
      succeeds: true,
    });
    const paidBookings = await Promise.all(
      retry.data.bookingIds.map((id) => getDoc(doc(db, 'bookings', id))),
    );
    assert.ok(paidBookings.every((snapshot) => snapshot.data().status === 'paid'));
    const renterUid = getAuth(renterApp).currentUser.uid;
    const vendorUid = getAuth(vendorApp).currentUser.uid;
    const renterVisible = await getDocs(
      query(collection(db, 'bookings'), where('renterUid', '==', renterUid)),
    );
    const vendorDb = getFirestore(vendorApp);
    const vendorVisible = await getDocs(
      query(collection(vendorDb, 'bookings'), where('vendorUid', '==', vendorUid)),
    );
    assert.deepEqual(
      renterVisible.docs
        .filter((snapshot) => snapshot.data().checkoutId === retry.data.checkoutId)
        .map((snapshot) => snapshot.id)
        .sort(),
      retry.data.bookingIds.slice().sort(),
    );
    assert.deepEqual(
      vendorVisible.docs
        .filter((snapshot) => snapshot.data().checkoutId === retry.data.checkoutId)
        .map((snapshot) => snapshot.id)
        .sort(),
      retry.data.bookingIds.slice().sort(),
    );
  });

  const bookingId = result.data.bookingId;
  const failPayment = httpsCallable(
    getFunctions(renterApp),
    'simulateEmulatorPayment',
  );
  await failPayment({ bookingId, succeeds: false });
  await failPayment({ bookingId, succeeds: false });

  const booking = (await getDoc(doc(db, 'bookings', bookingId))).data();
  const gear = (await getDoc(gearRef)).data();
  assert.equal(booking.status, 'payment_failed');
  assert.equal(gear.stockCount, initialStock);
  assert.equal(
    gear.occupiedSlots.some((slot) => slot.bookingId === bookingId),
    false,
  );
  await rulesEnvironment.withSecurityRulesDisabled(async (context) => {
    assert.equal(
      (
        await getDoc(
          doc(context.firestore(), 'test_inbox', `${bookingId}_paid`),
        )
      ).exists(),
      false,
    );
  });
});

test('daily bookings lock their rate and local edits and cancellation are simulated', async () => {
  const db = getFirestore(renterApp);
  const gearRef = doc(db, 'gear', 'demo-hiking-pack');
  const before = (await getDoc(gearRef)).data();
  const startAtMillis = Date.now() + 150 * 60 * 60 * 1000;
  const reserve = httpsCallable(getFunctions(renterApp), 'reserveGear');
  const { data } = await reserve({
    gearId: 'demo-hiking-pack',
    startAtMillis,
    billingUnit: 'daily',
    rentalUnits: 2,
  });
  const bookingId = data.bookingId;
  let booking = (await getDoc(doc(db, 'bookings', bookingId))).data();
  assert.equal(booking.billingUnit, 'daily');
  assert.equal(booking.rentalUnits, 2);
  assert.equal(booking.rentalHours, 48);
  assert.equal(booking.agreedRate, before.dailyRate);
  assert.equal(booking.totalAmount, before.dailyRate * 2);
  assert.equal(booking.endAt.toMillis() - booking.startAt.toMillis(), 48 * 3600000);
  const afterReserve = (await getDoc(gearRef)).data();
  assert.equal(afterReserve.stockCapacity, before.stockCapacity);
  assert.equal(afterReserve.stockCount, before.stockCount);

  await httpsCallable(getFunctions(renterApp), 'simulateEmulatorPayment')({
    bookingId,
  });
  const preview = (
    await httpsCallable(getFunctions(renterApp), 'previewBookingChange')({
      bookingId,
      mode: 'edit',
      rentalUnits: 1,
      startAtMillis,
    })
  ).data;
  assert.equal(preview.newTotal, before.dailyRate);
  assert.equal(preview.adjustment, -before.dailyRate);
  const change = (
    await httpsCallable(getFunctions(renterApp), 'applyBookingChange')({
      bookingId,
      mode: 'edit',
      rentalUnits: 1,
      startAtMillis,
      expectedTotalAmount: preview.expectedTotalAmount,
      expectedStartAtMillis: preview.expectedStartAtMillis,
      expectedEndAtMillis: preview.expectedEndAtMillis,
    })
  ).data;
  assert.equal(change.noMoneyMoved, true);
  booking = (await getDoc(doc(db, 'bookings', bookingId))).data();
  assert.equal(booking.totalAmount, before.dailyRate);
  assert.equal(booking.agreedRate, before.dailyRate);
  assert.equal(booking.rentalHours, 24);
  const adjustmentReceipts = await getDocs(
    query(
      collection(db, 'test_inbox'),
      where('bookingId', '==', bookingId),
      where('renterUid', '==', getAuth(renterApp).currentUser.uid),
    ),
  );
  const adjustmentReceipt = adjustmentReceipts.docs.find(
    (receipt) => receipt.data().type === 'adjustment',
  );
  assert.ok(adjustmentReceipt);
  assert.equal(adjustmentReceipt.data().noMoneyMoved, true);

  const cancelPreview = (
    await httpsCallable(getFunctions(renterApp), 'previewBookingChange')({
      bookingId,
      mode: 'cancel',
    })
  ).data;
  const cancelled = await httpsCallable(
    getFunctions(renterApp),
    'applyBookingChange',
  )({
    bookingId,
    mode: 'cancel',
    expectedTotalAmount: cancelPreview.expectedTotalAmount,
    expectedStartAtMillis: cancelPreview.expectedStartAtMillis,
    expectedEndAtMillis: cancelPreview.expectedEndAtMillis,
  });
  assert.equal(cancelled.data.status, 'cancelled');
  assert.equal(
    (await getDoc(doc(db, 'bookings', bookingId))).data().status,
    'cancelled',
  );
  assert.equal(
    (await getDoc(gearRef)).data().occupiedSlots.some(
      (slot) => slot.bookingId === bookingId,
    ),
    false,
  );
});

test('concurrent overlapping reservations yield exactly one booking', async () => {
  const secondEmail = getAuth(secondRenterApp).currentUser.email;
  await signInWithEmailAndPassword(
    getAuth(secondRenterApp),
    secondEmail,
    demoPassword,
  );
  const startAtMillis = Date.now() + 72 * 60 * 60 * 1000;
  const reserveFirst = httpsCallable(getFunctions(renterApp), 'reserveGear');
  const reserveSecond = httpsCallable(
    getFunctions(secondRenterApp),
    'reserveGear',
  );
  const results = await Promise.allSettled([
    reserveFirst({
      gearId: 'demo-race-bike',
      startAtMillis,
      rentalHours: 2,
    }),
    reserveSecond({
      gearId: 'demo-race-bike',
      startAtMillis,
      rentalHours: 2,
    }),
  ]);
  assert.equal(results.filter((result) => result.status === 'fulfilled').length, 1);
  assert.equal(results.filter((result) => result.status === 'rejected').length, 1);
});

test('vendor accounts cannot reserve gear', async () => {
  await assert.rejects(
    httpsCallable(getFunctions(vendorApp), 'reserveGear')({
      gearId: 'demo-mountain-bike',
      startAtMillis: Date.now() + 96 * 60 * 60 * 1000,
      rentalHours: 2,
    }),
    (error) => error.code === 'functions/permission-denied',
  );
});

test('admin access is restricted to the separate admin role', async () => {
  const getDashboard = httpsCallable(getFunctions(adminApp), 'getAdminDashboard');
  const result = await getDashboard({ periodDays: 30 });
  assert.equal(result.data.periodDays, 30);
  assert.ok(result.data.conditions.good >= 0);
  await assert.rejects(
    httpsCallable(getFunctions(vendorApp), 'getAdminDashboard')({
      periodDays: 30,
    }),
    (error) => error.code === 'functions/permission-denied',
  );
  await assert.rejects(
    httpsCallable(getFunctions(adminApp), 'reserveGear')({
      gearId: 'demo-mountain-bike',
      startAtMillis: Date.now() + 120 * 60 * 60 * 1000,
      rentalHours: 2,
    }),
    (error) => error.code === 'functions/permission-denied',
  );
});

test('unpaid bookings expire and release their reservation idempotently', async () => {
  const reserve = httpsCallable(getFunctions(renterApp), 'reserveGear');
  const result = await reserve({
    gearId: 'demo-hiking-pack',
    startAtMillis: Date.now() + 96 * 60 * 60 * 1000,
    rentalHours: 2,
  });
  const bookingId = result.data.bookingId;
  const db = getFirestore(renterApp);
  await rulesEnvironment.withSecurityRulesDisabled(async (context) => {
    await updateDoc(doc(context.firestore(), 'bookings', bookingId), {
      createdAt: Timestamp.fromMillis(Date.now() - 16 * 60 * 1000),
    });
  });

  await expireUnpaidBookings.run();
  const expiredBooking = (await getDoc(doc(db, 'bookings', bookingId))).data();
  const gear = (await getDoc(doc(db, 'gear', 'demo-hiking-pack'))).data();
  assert.equal(expiredBooking.status, 'expired');
  assert.equal(gear.occupiedSlots.some((item) => item.bookingId === bookingId), false);
  const stockAfterFirstExpiry = gear.stockCount;

  await expireUnpaidBookings.run();
  assert.equal(
    (await getDoc(doc(db, 'gear', 'demo-hiking-pack'))).data().stockCount,
    stockAfterFirstExpiry,
  );
});
