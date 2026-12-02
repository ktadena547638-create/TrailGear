# TrailGear

TrailGear is a Flutter gear-rental app. Its local demo uses only the Firebase
Auth, Firestore, and Functions emulators; no paid Firebase account, Stripe
key, Cloudinary account, or Google OAuth credentials are required.

## Run the local demo

Prerequisites: Flutter, Node.js 22, Firebase CLI, and Java 21 or newer. Open
three PowerShell terminals in the project root.

### 1. Start the Firebase emulators

```powershell
$env:JAVA_HOME = "$env:ProgramFiles\Android\Android Studio\jbr"
$env:Path = "$env:JAVA_HOME\bin;$env:Path"
$env:FUNCTIONS_DISCOVERY_TIMEOUT = '60'
npm --prefix functions run prepare:demo
firebase emulators:start --project demo-trailgear --only auth,firestore,functions,pubsub
```

The Firebase Emulator UI is available at <http://127.0.0.1:4000>.

### 2. Seed local accounts, hub, and gear

```powershell
$env:GCLOUD_PROJECT = 'demo-trailgear'
$env:FIRESTORE_EMULATOR_HOST = '127.0.0.1:8080'
$env:FIREBASE_AUTH_EMULATOR_HOST = '127.0.0.1:9099'
npm --prefix functions run seed:demo
```

Sign in with `renter@trailgear.demo`, `vendor@trailgear.demo`, or
`admin@trailgear.demo`; all use `TrailGearDemo!2026`. The seed script sets
separate renter, vendor, and restricted admin custom claims and creates demo
hub and inventory records. These accounts are emulator-only.

To create or repair only the admin account on an already-running local Auth
Emulator, use the same local-only environment variables and run this targeted
seed instead of reseeding inventory or renter/vendor accounts:

```powershell
$env:GCLOUD_PROJECT = 'demo-trailgear'
$env:FIRESTORE_EMULATOR_HOST = '127.0.0.1:8080'
$env:FIREBASE_AUTH_EMULATOR_HOST = '127.0.0.1:9099'
npm --prefix functions run seed:admin
```

This command only ensures `admin@trailgear.demo`, its `admin` custom claim, and
its own profile document. It does not update gear, hubs, bookings, receipts, or
other accounts.

### 3. Run Flutter against the emulators

Android emulator:

```powershell
flutter run --dart-define=FIREBASE_USE_EMULATORS=true --dart-define=FIREBASE_PROJECT_ID=demo-trailgear --dart-define=FIREBASE_EMULATOR_HOST=10.0.2.2
```

Desktop or browser:

```powershell
flutter run --dart-define=FIREBASE_USE_EMULATORS=true --dart-define=FIREBASE_PROJECT_ID=demo-trailgear --dart-define=FIREBASE_EMULATOR_HOST=127.0.0.1
```

Local checkout asks you to simulate payment success or failure. No real money
is charged. A simulated failure cancels the reservation, releases its hold,
and allows an immediate retry. Renters can also add multiple items and
per-listing optional add-ons to a cart; every item shares the same pickup hub,
window, billing unit, and duration. The Functions emulator validates all
inventory, rates, add-ons, and availability together, then creates all holds
and simulated payment updates atomically. Successful payments, local booking
adjustments, and rental returns create itemized
`test_inbox` records visible in the Emulator UI and the renter's
**Profile > Receipt inbox**. Payment and adjustment simulations clearly state
that no money moved. Gear photos are selected with the device/browser picker,
compressed, and stored locally in Firestore. Cloudinary, FCM, Google sign-in,
and network map tiles are not used in emulator mode; the hub map is drawn
offline.

The admin account opens a separate utilization and fleet-condition dashboard.
It is not a vendor account and cannot manage gear or bookings.

The Functions emulator is the only supported backend for this demo. The
emulator commands above do not deploy anything. Demo secrets are invalid local
placeholders created by `prepare:demo`; never replace them with live secrets.

## Validate

The emulator integration suite uses isolated Auth, Firestore, Functions, and
Pub/Sub ports (9199, 8180, 5101, and 8185). It seeds only that temporary test
stack, not the local demo emulators on ports 9099, 8080, 5001, and 8085. The
test runner pins its emulator hosts to the isolated ports even when other
emulator environment variables are present.

```powershell
$env:JAVA_HOME = "$env:ProgramFiles\Android\Android Studio\jbr"
$env:Path = "$env:JAVA_HOME\bin;$env:Path"
flutter analyze
flutter test
npm --prefix functions run build
npm --prefix functions run test:unit
npm --prefix functions run test:emulator
```
