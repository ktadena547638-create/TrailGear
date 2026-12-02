const { getApps, initializeApp } = require('firebase-admin/app');
const { getAuth } = require('firebase-admin/auth');
const { FieldValue, getFirestore } = require('firebase-admin/firestore');

const PROJECT_ID = 'demo-trailgear';
const DEMO_PASSWORD = 'TrailGearDemo!2026';

function assertEmulatorProject() {
  if (
    process.env.GCLOUD_PROJECT !== PROJECT_ID ||
    (process.env.GOOGLE_CLOUD_PROJECT &&
      process.env.GOOGLE_CLOUD_PROJECT !== PROJECT_ID)
  ) {
    throw new Error(
      'Refusing to seed: GCLOUD_PROJECT must be exactly demo-trailgear.',
    );
  }
  if (
    process.env.FIREBASE_CONFIG &&
    process.env.FIREBASE_CONFIG.startsWith('{')
  ) {
    const config = JSON.parse(process.env.FIREBASE_CONFIG);
    if (config.projectId && config.projectId !== PROJECT_ID) {
      throw new Error('Refusing to seed: Firebase config is not the demo project.');
    }
  }
  assertLoopbackEmulator(
    'FIRESTORE_EMULATOR_HOST',
    Number(process.env.TRAILGEAR_FIRESTORE_EMULATOR_PORT) || 8080,
  );
  assertLoopbackEmulator(
    'FIREBASE_AUTH_EMULATOR_HOST',
    Number(process.env.TRAILGEAR_AUTH_EMULATOR_PORT) || 9099,
  );
}

function assertLoopbackEmulator(name, expectedPort) {
  const endpoint = process.env[name];
  if (!endpoint) {
    throw new Error(`Refusing to seed: ${name} is not set.`);
  }
  let parsed;
  try {
    parsed = new URL(`http://${endpoint}`);
  } catch {
    throw new Error(`Refusing to seed: ${name} is not a valid host:port.`);
  }
  if (
    !['localhost', '127.0.0.1', '[::1]'].includes(parsed.hostname) ||
    parsed.port !== String(expectedPort)
  ) {
    throw new Error(
      `Refusing to seed: ${name} must point to the local emulator on port ${expectedPort}.`,
    );
  }
}

async function ensureDemoUser(auth, db, { email, displayName, role }) {
  let user;
  try {
    user = await auth.getUserByEmail(email);
  } catch (error) {
    if (error.code !== 'auth/user-not-found') throw error;
    user = await auth.createUser({ email, password: DEMO_PASSWORD, displayName });
  }
  user = await auth.updateUser(user.uid, { password: DEMO_PASSWORD, displayName });
  await auth.setCustomUserClaims(user.uid, { role });
  await db.collection('users').doc(user.uid).set(
    {
      uid: user.uid,
      email,
      displayName,
      role,
      createdAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    },
    { merge: true },
  );
  return user;
}

async function seedDemo() {
  assertEmulatorProject();
  if (getApps().length === 0) initializeApp({ projectId: PROJECT_ID });
  const db = getFirestore();
  db.settings({
    host: process.env.FIRESTORE_EMULATOR_HOST,
    ssl: false,
  });
  const auth = getAuth();
  if (process.argv.includes('--admin-only')) {
    const admin = await ensureDemoUser(auth, db, {
      email: 'admin@trailgear.demo',
      displayName: 'Demo Administrator',
      role: 'admin',
    });
    console.log(`Ensured the local admin account (${admin.email}).`);
    await getApps()[0].delete();
    return;
  }
  const vendor = await ensureDemoUser(auth, db, {
    email: 'vendor@trailgear.demo',
    displayName: 'Demo Vendor',
    role: 'vendor',
  });
  const admin = await ensureDemoUser(auth, db, {
    email: 'admin@trailgear.demo',
    displayName: 'Demo Administrator',
    role: 'admin',
  });
  await ensureDemoUser(auth, db, {
    email: 'renter@trailgear.demo',
    displayName: 'Demo Renter',
    role: 'renter',
  });

  await db.collection('hubs').doc('demo-eden-ridge').set(
    {
      name: 'Eden Ridge Trail Hub',
      latitude: 7.1122,
      longitude: 125.5406,
      address: 'Eden Nature Park, Davao City',
      updatedAt: FieldValue.serverTimestamp(),
    },
    { merge: true },
  );

  const gear = [
    {
      id: 'demo-mountain-bike',
      name: 'Trail-ready hardtail bike',
      category: 'Mountain Bikes',
      description: 'A dependable hardtail for local trail rides.',
      size: 'Medium',
      hourlyRate: 250,
      dailyRate: 1200,
      stockCount: 4,
      addOns: [
        {
          id: 'helmet',
          name: 'Helmet rental',
          hourlyRate: 25,
          dailyRate: 100,
        },
        {
          id: 'bike-lock',
          name: 'Bike lock',
          hourlyRate: 10,
          dailyRate: 40,
        },
      ],
    },
    {
      id: 'demo-hiking-pack',
      name: 'Day-hike backpack',
      category: 'Hiking Packs',
      description: 'A comfortable 25 L pack for a day on the trail.',
      size: '25 L',
      hourlyRate: 80,
      dailyRate: 350,
      stockCount: 5,
      addOns: [
        {
          id: 'trekking-poles',
          name: 'Trekking poles',
          hourlyRate: 20,
          dailyRate: 80,
        },
      ],
    },
    {
      id: 'demo-camping-tent',
      name: 'Two-person camping tent',
      category: 'Camping Tents',
      description: 'A lightweight tent for an overnight trip.',
      size: '2 person',
      hourlyRate: 120,
      dailyRate: 550,
      stockCount: 3,
      addOns: [
        {
          id: 'camp-lantern',
          name: 'Camp lantern',
          hourlyRate: 15,
          dailyRate: 60,
        },
      ],
    },
    {
      id: 'demo-race-bike',
      name: 'Demo race bike',
      category: 'Mountain Bikes',
      description: 'Single-stock fixture for concurrency checks.',
      size: 'Medium',
      hourlyRate: 200,
      dailyRate: 900,
      stockCount: 1,
    },
  ];
  for (const item of gear) {
    const reference = db.collection('gear').doc(item.id);
    const snapshot = await reference.get();
    const listing = {
      ...item,
      hubId: 'demo-eden-ridge',
      hubName: 'Eden Ridge Trail Hub',
      vendorUid: vendor.uid,
      addOns: snapshot.exists
        ? snapshot.data().addOns ?? item.addOns ?? []
        : item.addOns ?? [],
      photoUrl: snapshot.exists ? snapshot.data().photoUrl ?? '' : '',
      catalogSection: item.category.includes('Tent') || item.category.includes('Pack')
        ? 'Camp'
        : 'Trail',
      condition: snapshot.exists ? snapshot.data().condition ?? 'good' : 'good',
      conditionNotes: snapshot.exists ? snapshot.data().conditionNotes ?? '' : '',
      underRepair: snapshot.exists ? snapshot.data().underRepair ?? false : false,
      paused: snapshot.exists ? snapshot.data().paused ?? false : false,
      rentable: snapshot.exists ? snapshot.data().rentable ?? true : true,
      reviewCount: snapshot.exists ? snapshot.data().reviewCount ?? 0 : 0,
      ratingTotal: snapshot.exists ? snapshot.data().ratingTotal ?? 0 : 0,
      stockCapacity: snapshot.exists
        ? snapshot.data().stockCapacity ??
          (Number(snapshot.data().stockCount) || 0) +
            (snapshot.data().occupiedSlots ?? []).filter((slot) =>
              ['pending', 'paid', 'active'].includes(slot.status),
            ).length
        : item.stockCount,
      updatedAt: FieldValue.serverTimestamp(),
    };
    if (snapshot.exists) {
      const { stockCount, ...listingUpdates } = listing;
      await reference.set(
        {
          ...listingUpdates,
          ...(snapshot.data().occupiedSlots === undefined
            ? { occupiedSlots: [] }
            : {}),
        },
        { merge: true },
      );
    } else {
      await reference.set({
        ...listing,
        occupiedSlots: [],
        createdAt: FieldValue.serverTimestamp(),
      });
    }
  }
  console.log(
    `Seeded demo-trailgear emulators. Demo accounts: renter@trailgear.demo, vendor@trailgear.demo, and admin@trailgear.demo. All use the demo password.`,
  );
  await getApps()[0].delete();
}

seedDemo().catch((error) => {
  console.error(error.message || error);
  Promise.all(getApps().map((app) => app.delete())).finally(() => {
    process.exitCode = 1;
  });
});
