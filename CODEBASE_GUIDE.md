# TrailGear Codebase Study Guide

A plain-English, read-only audit of **`d:\Flutter\trailgear_project`**, built to help an IT Business Analyst understand how every Dart file and Android/Firebase configuration file connects the UI, business logic, Firestore database, and security rules.

---

## 1. System Architecture Overview

### How a User Action Flows Through TrailGear

```text
+-------------------------------------------------------------------+
| 1. Screen / Widget (UI)                                           |
|    e.g., BookingScreen, LoginScreen, VendorScannerScreen          |
|    Captures button taps, form inputs, QR scans, and displays data |
+-------------------------------------------------------------------+
                               |
                               v
+-------------------------------------------------------------------+
| 2. Provider (Riverpod State & Streams)                            |
|    e.g., bookingServiceProvider, gearProvider, userProfileProvider|
|    Connects UI to live Firestore streams and shared app state     |
+-------------------------------------------------------------------+
                               |
                               v
+-------------------------------------------------------------------+
| 3. Service (Business Logic & Transactions)                        |
|    e.g., BookingService, AuthService, GearReviewService           |
|    Validates rules, calculates totals, runs atomic transactions   |
+-------------------------------------------------------------------+
                               |
                               v
+-------------------------------------------------------------------+
| 4. Firebase Auth & Cloud Firestore (Database)                     |
|    e.g., users, hubs, gear, bookings, reviews, notifications      |
|    Stores documents & pushes real-time updates back to Providers  |
+-------------------------------------------------------------------+
                               |
                               v
+-------------------------------------------------------------------+
| 5. firestore.rules (Server-Side Security)                         |
|    Checks auth, role (renter/staff/vendor/admin), blacklist flag, |
|    field allowlists, types, and immutable history before writing  |
+-------------------------------------------------------------------+
```

### App Roles (RBAC)
- **renter:** Browses hubs/gear, books items (single or cart), pays, displays QR pass, manages upcoming/active bookings, submits reviews.
- **staff:** Hub-scoped vendor operator who manages assigned hub gear condition/availability, scans QR passes, confirms pickups/returns.
- **vendor:** Manages their gear's condition/availability, views fleet/sales metrics, scans QR passes, handles pickups/returns.
- **admin:** Full access to Overview analytics, Users & Roles management, Hubs CRUD, Gear CRUD/retire, and workspace switching into Vendor/Renter views.

### Firestore Collections & Key Fields

| Collection | Document ID | Purpose | Key Fields |
| :--- | :--- | :--- | :--- |
| **`users`** | `{uid}` (Firebase Auth UID) | User profile, role, status, and push token | `uid`, `email`, `displayName`, `username`, `phone`, `bio`, `selfieUrl`, `selfiePublicId`, `role` (`renter`/`staff`/`vendor`/`admin`), `assignedHubId`, `publicId` (6-digit code), `isBlacklisted`, `status`, `isDeleted`, `fcmToken`, `fcmTokenUpdatedAt`, `createdAt`, `updatedAt` |
| **`hubs`** | `{hubId}` | Physical rental hub locations & status | `name`, `latitude`, `longitude`, `address`, `operatingHours`, `status` (`active`/`renovation`/`closed`), `updatedAt`, `createdAt` |
| **`gear`** | `{gearId}` | Rental catalog items, stock, slots & rating aggregates | `name`, `category`, `description`, `size`, `specifications`, `catalogSection`, `condition` (`good`/`fair_worn`/`damaged`/`retired`), `conditionNotes`, `underRepair`, `paused`, `pausedByHub`, `rentable`, `hourlyRate`, `dailyRate`, `stockCount`, `stockCapacity`, `hubId`, `hubName`, `vendorUid`, `vendorName`, `photoUrl`, `occupiedSlots` (list of `{bookingId, startAt, endAt, status}`), `reviewCount`, `ratingTotal`, `ratingAvg`, `rating`, `addOns` (list up to 10), `createdAt`, `updatedAt` |
| **`bookings`** | `{bookingId}` | Primary rental orders & lifecycle state | `checkoutId`, `gearId`, `gearName`, `hubId`, `hubName`, `vendorUid`, `renterUid`, `renterName`, `renterPhotoUrl`, `billingUnit` (`hourly`/`daily`), `rentalUnits`, `rentalHours`, `agreedRate`, `totalAmount`, `addOns`, `status` (`pending`/`paid`/`active`/`returned`/`cancelled`/`expired`/`payment_failed`), `paymentStatus`, `paymentMethod`, `startAt`, `endAt`, `paidAt`, `activatedAt`, `pickedUpAt`, `returnedAt`, `lateFeeAmount`, `lateFeeStatus`, `reviewed`, `rating`, `serverTimestamp`, `createdAt`, `updatedAt` |
| **`rentals`** | `{bookingId}` | Legacy/rule-supported alias for rental docs in `firestore.rules` | Same security model as `bookings` (read by vendor or owning renter; renter can only update `reviewed`, `rating`, `updatedAt`). Active Dart services write to `bookings`. |
| **`checkouts`** | `{checkoutId}` | Groups multi-item cart bookings into one payment session | `renterUid`, `bookingIds`, `totalAmount`, `status`, `noMoneyMoved`, `createdAt`, `updatedAt` |
| **`reviews`** | `{bookingId}` | One customer review per returned booking (also mirrored in rules under `gear/{gearId}/reviews/{reviewId}`) | `bookingId`, `gearId`, `renterUid`, `renterId`, `userId`, `renterName`, `reviewerName`, `rating` (1–5), `text`, `comment`, `createdAt`, `updatedAt` |
| **`notifications`** | `{notificationId}` | Spark-plan in-app notification feed filtered by role/user | `title`, `message`, `type`, `targetRole`, `targetUid`, `hubId`, `relatedId`, `readBy` (list of UIDs), `createdAt` |
| **`vendorRevenue`** | `{revenueId}` (`{bookingId}`) | Immutable financial ledger entry written when a rental is returned | `bookingId`, `vendorUid`, `hubId`, `gearId`, `amount`, `lateFeeAmount`, `createdAt` |
| **`test_inbox`** | `{receiptId}` | Immutable itemized local receipt log (payment, return, adjustment) | `type` (`payment`/`return`/`adjustment`), `noMoneyMoved`, `bookingId`, `renterUid`, `vendorUid`, `gearName`, `hubName`, `billingUnit`, `rentalUnits`, `agreedRate`, `total`, `items`, `createdAt` |
| **`_clock`** | `{uid}` | Per-user server timestamp anchor for tamper-resistant timers | `ts` (Firestore server timestamp) |

---

## 2. File-by-File Breakdown

### Entry Point & Config (`lib/main.dart`, `lib/config/`)

- **`lib/main.dart`**
  - **Role:** App entry point that configures the status bar, initializes Firebase, registers the background FCM handler, and launches the Riverpod-wrapped `TrailGearApp`.
  - **Key Classes / Functions / State:** `main()`, `TrailGearApp` (`ConsumerWidget`) watching `appRouterProvider`. Falls back to `BootstrapErrorScreen` if Firebase initialization fails.
  - **Data & Connections:** Imports `config/env.dart`, `services/firebase_runtime.dart`, `services/notification_service.dart`, `routing/app_router.dart`, `theme/app_theme.dart`, and `screens/bootstrap_error_screen.dart`.

- **`lib/config/env.dart`**
  - **Role:** Centralizes compile-time `--dart-define` flags for Firebase config, emulator hosts/ports, Stripe key, and simulated payment mode.
  - **Key Classes / Functions / State:** `Env` static constants including `simulatePayments` (defaults `true`), `useFirebaseEmulators` (defaults `false`), `isLocalMode`, `useSimulatedPayments`, and emulator ports (`9099`, `8080`, `5001`, `9199`).
  - **Data & Connections:** Read by `main.dart`, `firebase_runtime.dart`, `auth_service.dart`, `payment_service.dart`, `notification_service.dart`, map widgets, and booking/cart UI.

---

### Models (`lib/models/`)

- **`lib/models/app_state.dart`**
  - **Role:** Holds renter discovery filter state (hub, category, section, selected gear, rental hours, start time).
  - **Key Classes / Functions / State:** `AppState` (`Equatable`) with `copyWith()`.
  - **Data & Connections:** Managed by `appStateProvider` and consumed by `RenterExploreScreen`.

- **`lib/models/booking.dart`**
  - **Role:** Represents a single rental order and converts Firestore `bookings` documents into typed Dart objects.
  - **Key Classes / Functions / State:** `BookingStatus` enum (`pending`, `paid`, `active`, `returned`, `cancelled`, `expired`, `paymentFailed`), `Booking`, `Booking.fromDocument()`, `bookingStatusFromString()`.
  - **Data & Connections:** Reads `bookings` documents; embeds `GearAddOn` list; used across booking, cart, QR pass, handover, sales, and fleet metric layers.

- **`lib/models/booking_slot.dart`**
  - **Role:** Represents an occupied time window on a gear item and computes whether overlapping stock capacity allows a new booking.
  - **Key Classes / Functions / State:** `BookingSlot`, `BookingSlot.fromMap()`, and sweep-line helper `hasAvailableBookingCapacity()`.
  - **Data & Connections:** Parsed from `gear.occupiedSlots`; used by `BookingService`, `BookingScreen`, `CartScreen`, and `gearBookingsProvider`.

- **`lib/models/gear_add_on.dart`**
  - **Role:** Defines an optional gear add-on (e.g., safety gear pack) with hourly and daily pricing.
  - **Key Classes / Functions / State:** `GearAddOn` with `rateFor(billingUnit)`, `fromMap()`, `toMap()`.
  - **Data & Connections:** Stored inside `gear.addOns` and copied into `bookings.addOns` at reservation time.

- **`lib/models/gear_item.dart`**
  - **Role:** Represents a catalog gear listing, computing stock capacity, average rating, category icon, and rentability status messages.
  - **Key Classes / Functions / State:** `GearItem`, `averageRating`, `canBeRented`, `availabilityMessage`, `icon`, `fromDocument()`, `toMap()`.
  - **Data & Connections:** Maps to/from `gear` collection; uses `GearAddOn`; consumed by Explore, Booking, Cart, Manage Gear, and Fleet Metrics.

- **`lib/models/hub.dart`**
  - **Role:** Represents a physical TrailGear rental hub with coordinates, operating hours, and operational status.
  - **Key Classes / Functions / State:** `Hub`, `defaultOperatingHours`, `validStatuses` (`active`, `renovation`, `closed`), `isActive`, `statusLabel`, `fromDocument()`, `toMap()`, `copyWith()`.
  - **Data & Connections:** Maps to/from `hubs` collection; consumed by `HubService`, `HubMap`, `OfflineHubMap`, `AdminDashboardScreen`, and booking validation.

---

### Providers (`lib/providers/`)

- **`lib/providers/admin_service_provider.dart`** — Exposes singleton `AdminService` via Riverpod `adminServiceProvider`.
- **`lib/providers/app_state_provider.dart`** — `NotifierProvider<AppStateController, AppState>` storing selected hub, category, section, gear, hours, and start time with `selectHub`, `selectCategory`, `selectSection`, `resetFilters`, `selectGear`, `setRentalHours`, `setStartAt`.
- **`lib/providers/auth_service_provider.dart`** — Exposes `AuthService` via `authServiceProvider`.
- **`lib/providers/auth_state_provider.dart`** — `StreamProvider<User?>` streaming `FirebaseAuth.instance.authStateChanges()`; drives login/logout redirects and user-scoped streams.
- **`lib/providers/booking_service_provider.dart`** — Exposes `BookingService` via `bookingServiceProvider`.
- **`lib/providers/gear_bookings_provider.dart`** — `StreamProvider.family<List<BookingSlot>, String>` watching `gear/{gearId}.occupiedSlots` through `BookingService.watchGearBookings()`.
- **`lib/providers/gear_provider.dart`** — `StreamProvider<List<GearItem>>` watching `gear` collection; also exports shared helper `filterVendorManagedGear()` so Vendor Dashboard metrics and Manage Gear lists use identical filtering.
- **`lib/providers/gear_review_service_provider.dart`** — Exposes `GearReviewService` via `gearReviewServiceProvider`.
- **`lib/providers/gear_service_provider.dart`** — Exposes `GearService` via `gearServiceProvider`.
- **`lib/providers/hub_service_provider.dart`** — Exposes `HubService` via `hubServiceProvider`.
- **`lib/providers/hubs_provider.dart`** — `StreamProvider<List<Hub>>` watching the `hubs` collection via `HubService.watchHubs()`.
- **`lib/providers/notification_service_provider.dart`** — Exposes `NotificationService` via `notificationServiceProvider`.
- **`lib/providers/rental_cart_provider.dart`** — `RentalCartEntry` and `RentalCartController` (`NotifierProvider`) holding items to rent together. Auto-clears when signed-in user changes and enforces that all cart items belong to the same pickup hub.
- **`lib/providers/renter_bookings_provider.dart`** — `StreamProvider<List<Booking>>` watching bookings where `renterUid == current user`.
- **`lib/providers/user_profile_provider.dart`** — `StreamProvider<Map<String, dynamic>>` watching `users/{uid}` for the signed-in user; drives router profile completion, blacklist checks, and role checks.
- **`lib/providers/user_profile_service_provider.dart`** — Exposes `UserProfileService` via `userProfileServiceProvider`.
- **`lib/providers/vendor_bookings_provider.dart`** — `StreamProvider<List<Booking>>` calling `BookingService.watchAllBookings()` when signed in (restricted by `firestore.rules` to vendor/staff/admin).

---

### Routing (`lib/routing/`)

- **`lib/routing/app_router.dart`**
  - **Role:** Defines all GoRouter routes and enforces authentication, blacklist sign-out, mandatory profile completion (`username`), and role-based route guards.
  - **Key Classes / Functions / State:** `appRouterProvider` listens to `authStateProvider` and `userProfileProvider` to call `router.refresh()`. Routes: `/`, `/loading`, `/login`, `/complete-profile`, `/profile`, `/edit-profile`, `/selfie`, `/renter`, `/renter/explore`, `/cart`, `/booking`, `/pass`, `/inbox`, `/admin`, `/vendor`, `/vendor/manage`, `/vendor/scanner`, `/auth-error`.
  - **Data & Connections:** Reads `authStateProvider`, `userProfileProvider`, `authServiceProvider`. Admin users can preview `/vendor` and `/renter` routes, while vendors and renters are restricted to their own route sets.

---

### Services (`lib/services/`)

- **`lib/services/admin_service.dart`**
  - **Role:** Provides admin analytics aggregation, live user listing, role/hub assignment, blacklisting, account removal, and 6-digit `publicId` backfilling.
  - **Key Methods:** `getDashboard(periodDays)` (computes completed rentals, condition counts, most/least used gear), `watchUsers()`, `updateUserRole()` (blocks demoting the last admin), `setUserBlacklisted()`, `removeUserAccount()`, `backfillMissingPublicIds()`.
  - **Data & Connections:** Reads/writes `users`, `gear`, and `bookings`.

- **`lib/services/auth_service.dart`**
  - **Role:** Handles email/password sign-in, registration (with optional selfie upload and cleanup rollback on error), Google Sign-In, sign-out, and role resolution.
  - **Key Methods:** `signIn()`, `register()`, `signInWithGoogle()`, `signOut()`, `getUserRole()`, `hasVendorRole()`, `hasAdminRole()`. Assigns `admin` to the very first user if no admin exists yet, otherwise `renter`. Blocks deleted/blacklisted accounts.
  - **Data & Connections:** Uses Firebase Auth, `GoogleSignIn`, `CloudinarySelfieService`, and reads/writes `users`.

- **`lib/services/booking_service.dart`**
  - **Role:** Core transactional engine for TrailGear bookings, cart checkouts, simulated payments, QR handover, returns with late-fee calculation, booking changes/cancellations, and notification logging.
  - **Key Methods:**
    - `reserve()` / `reserveCart()`: Atomic Firestore transaction validating hub status, gear rentability, and `hasAvailableBookingCapacity()`, writing `bookings` (and `checkouts`) and appending `occupiedSlots` on `gear`.
    - `watchRenterBookings()`, `watchVendorBookings()`, `watchAllBookings()`, `watchGearBookings()`, `getById()`.
    - `simulateEmulatorPayment()` / `simulateEmulatorCheckout()` -> `_settleBookings()`: Moves `pending` -> `paid` (or `payment_failed` releasing slots), creates `test_inbox` payment receipt, and logs a vendor notification.
    - `confirmPickup()` / `verifyHandover()`: Moves `paid` -> `active`, sets `activatedAt`/`pickedUpAt`, updates `occupiedSlots`, logs pickup notification.
    - `returnRental()`: Moves `active` -> `returned`, calculates simulated late fee after 15-minute grace period, removes slot from `gear.occupiedSlots`, writes `test_inbox` return receipt and immutable `vendorRevenue` record, logs return notification.
    - `previewChange()` / `applyChange()`: Handles edit/extend/shorten/cancel with capacity re-checks and adjustment receipts.
    - `createPaymentIntent()` / `confirmPayment()`: Stubs throwing `UnsupportedError` in Spark mode (live Stripe Cloud Functions disabled).
  - **Data & Connections:** Reads/writes `bookings`, `checkouts`, `gear`, `hubs`, `users`, `test_inbox`, `vendorRevenue`, and `notifications`.

- **`lib/services/cloudinary_selfie_service.dart`**
  - **Role:** Compresses profile/selfie images into a 1:1 square JPEG under 460 KB encoded as a `data:image/jpeg;base64,...` URI for local Firestore profile storage.
  - **Key Methods:** `compressToSquareJpeg()`, `uploadSelfie()`.
  - **Data & Connections:** Checks `FirebaseAuth.currentUser?.uid`; used by `AuthService`, `UserProfileService`, and `profile_photo_picker.dart`. (Despite the class name, it encodes locally as a base64 data URI for Spark mode rather than calling an external Cloudinary endpoint.)

- **`lib/services/firebase_runtime.dart`**
  - **Role:** Initializes Firebase for local emulator mode (`demo-trailgear`), web (`--dart-define` options), or native Android/iOS (`google-services.json`), and enables Firestore offline persistence.
  - **Key Methods:** `FirebaseRuntime.initialize()`.
  - **Data & Connections:** Reads `Env`; configures `FirebaseAuth` and `FirebaseFirestore` instances.

- **`lib/services/gear_photo_service.dart`**
  - **Role:** Compresses gear listing photos (max 1280px, under 460 KB) into JPEG base64 data URIs for Firestore storage.
  - **Key Methods:** `compressToDataUri()`.
  - **Data & Connections:** Used by `GearEditorDialog`.

- **`lib/services/gear_review_service.dart`**
  - **Role:** Streams gear/booking reviews and saves/edits reviews inside an atomic transaction that recalculates gear rating aggregates.
  - **Key Methods:** `watchGearReviews()`, `getBookingReview()`, `watchBookingReview()`, `saveReview()` (validates ownership and `returned` status; updates `reviews/{bookingId}`, `gear/{gearId}` rating counters, and `bookings/{bookingId}` flags).
  - **Data & Connections:** Reads/writes `reviews`, `gear`, and `bookings`.

- **`lib/services/gear_service.dart`**
  - **Role:** CRUD service for gear listings with optimistic stock-conflict checking and safe soft-retirement.
  - **Key Methods:** `watchGear()`, `save()` (transaction checks `expectedStockCount`), `delete()` (blocks retiring if `pending`/`paid`/`active` bookings exist, then marks `retired`/`paused`), `updateConditionAndAvailability()` (restricted update path for vendor/staff).
  - **Data & Connections:** Reads/writes `gear` and queries `bookings` before retiring.

- **`lib/services/hub_service.dart`**
  - **Role:** Manages rental hubs and cascades hub name/status changes to linked gear and vendor assignments via Firestore write batches.
  - **Key Methods:** `watchHubs()`, `createHub()`, `countOpenBookingsForHub()`, `countInProgressBookingsForHub()`, `updateHub()` (auto-pauses/unpauses gear via `pausedByHub`), `deleteHub()` (blocks if paid/active rentals exist; unassigns vendors and retires hub gear).
  - **Data & Connections:** Reads/writes `hubs`, `gear`, `users`, and queries `bookings`.

- **`lib/services/notification_service.dart`**
  - **Role:** Combines local scheduled rental countdown reminders (15-min & 5-min warnings), FCM device token registration, and Firestore in-app notification feed streaming.
  - **Key Methods:** `firebaseMessagingBackgroundHandler()`, `initialize()`, `registerDevice()`, `scheduleRentalAlerts()`, `cancelRentalAlerts()`, `logSystemNotification()`, `watchSystemNotifications()`, `markAllAsRead()`.
  - **Data & Connections:** Reads/writes `users` (`fcmToken`) and `notifications` (`readBy`).

- **`lib/services/payment_service.dart`**
  - **Role:** Coordinates payment execution for single bookings and carts, defaulting to simulated TrailGear Pay in Spark mode (with Stripe Payment Sheet code retained for future Blaze mode).
  - **Key Methods:** `payForBooking()`, `payForCheckout()`, `PaymentResult` enum.
  - **Data & Connections:** Delegates to `BookingService` and checks `Env.useSimulatedPayments` / `Env.stripePublishableKey`.

- **`lib/services/server_clock.dart`**
  - **Role:** Synchronizes a monotonic stopwatch against a Firestore server timestamp so countdown timers are resistant to device clock tampering.
  - **Key Methods:** `synchronize()`, `now` getter, `rentalDeadline()`.
  - **Data & Connections:** Writes/reads `_clock/{uid}` on the server (falls back to device clock offline).

- **`lib/services/user_profile_service.dart`**
  - **Role:** Reads and updates the current user's profile fields and profile photo.
  - **Key Methods:** `watchCurrentProfile()`, `watchProfile()`, `updateProfile()`, `updatePhoto()`, `deletePhoto()`.
  - **Data & Connections:** Updates Firebase Auth display name/photo URL and `users/{uid}` in Firestore; uses `CloudinarySelfieService`.

---

### Theme (`lib/theme/`)

- **`lib/theme/app_colors.dart`** — Defines the TrailGear color palette (`kPineGreen`, `kChalkWhite`, `kPureWhite`, `kTrailCharcoal`, `kSlateMoss`, `kWarningAmber`, `kStoneBorder`, `kLightGreen`, `kSuccessGreen`, `kAlertRed`).
- **`lib/theme/app_theme.dart`** — Exports `buildAppTheme()` configuring Material 3 `ThemeData` (AppBar, Card, InputDecoration, Elevated/Filled/OutlinedButton, and FAB styles).

---

### Utilities (`lib/utils/`)

- **`lib/utils/currency.dart`** — Philippine Peso formatting (`formatPhp()`), editable numeric formatting (`formatNumberInput()`), and strict numeric parsing (`parseNumberInput()`).
- **`lib/utils/date_format.dart`** — Human-readable date helpers: `formatReadableDateTime()`, `formatReadableDate()`, `formatReadableDateRange()`.
- **`lib/utils/error_mapper.dart`** — `ErrorMapper.message()` translates `FirebaseAuthException`, Google Sign-In `PlatformException` (including `ApiException 10`), `FirebaseException`, `StripeException`, and Dart errors into plain-English UI messages.
- **`lib/utils/fleet_metrics.dart`** — `FleetMetrics.compute()` calculates `readyToRent`, `forPickup`, `inUse`, and `inactiveOrInRepair` counts from live `GearItem` and `Booking` lists.
- **`lib/utils/sales_metrics.dart`** — `SalesSummary.fromBookings()` computes gross/base/add-on sales, order counts by status, and average order value; `buildBookingsCsv()` exports bookings and summary totals to CSV; helpers `isRevenueBooking()`, `bookingAddOnAmount()`, `bookingActivityDate()`.

---

### Screens (`lib/screens/`)

- **`lib/screens/admin_dashboard_screen.dart`** — Three-tab Admin console (**Overview**, **Users & Roles**, **Manage Hubs**). Shows live fleet breakdown chips, sales overview & calendar, CSV export, live fleet GPS map, gear performance/condition drilldowns, user search/role/hub assignment/blacklist/removal, and hub CRUD with cascading status updates.
- **`lib/screens/booking_screen.dart`** — Single-item reservation screen. Lets renters choose date, hourly/daily billing unit, duration, pickup time slot, and optional safety gear add-ons; validates live capacity via `gearBookingsProvider`, calls `BookingService.reserve()` + `PaymentService.payForBooking()`, and pushes `/pass`.
- **`lib/screens/bootstrap_error_screen.dart`** — Friendly fallback screen displayed by `main.dart` if Firebase fails to initialize.
- **`lib/screens/cart_screen.dart`** — Multi-item shared-hub checkout screen. Lets renters select one shared pickup date/time/billing unit/duration for all cart items, verifies capacity for each item, runs `reserveCart()` + `payForCheckout()`, clears the cart, and opens `/pass` with a list of bookings.
- **`lib/screens/complete_profile_screen.dart`** — Onboarding gate shown by `app_router.dart` when a signed-in user has no `username` yet; collects display name, username, optional phone/bio, and profile photo.
- **`lib/screens/edit_profile_screen.dart`** — Lets signed-in users update their name, username, phone, bio, and profile photo from `/profile`.
- **`lib/screens/login_screen.dart`** — Sign-in / Register screen with `SegmentedButton` mode toggle, optional registration selfie picker, email/password submission, and Google Sign-In button.
- **`lib/screens/manage_gear_screen.dart`** — Inventory list showing all gear items with expandable `GearReviewsPanel`. Admins can add, edit, or retire gear; vendors/staff can update condition and availability only.
- **`lib/screens/profile_screen.dart`** — Displays user avatar, name, 6-digit `publicId`, `@username`, email, phone, bio, role badge, Edit Profile link, Receipt Inbox link, Admin Workspace Switcher (for admins), and Sign out button.
- **`lib/screens/qr_receipt_screen.dart`** — Displays one or more offline-ready TrailGear QR passes encoding booking JSON (`bookingId`, `renterUid`, `gearId`, `duration`, `serverTimestamp`, pricing, window), itemized receipt summary, and live `RentalCountdown` for active rentals.
- **`lib/screens/receipt_inbox_screen.dart`** — Streams the current renter's `test_inbox` collection showing itemized payment, return, and simulated adjustment receipts.
- **`lib/screens/renter_bookings_screen.dart`** — Lists the renter's bookings sorted newest-first with `GearThumbnail`, `StatusBadge`, QR pass button (paid/active), `BookingManageButton` (pending/paid/active), and `ReviewActionButton` (returned).
- **`lib/screens/renter_dashboard_screen.dart`** — Main renter shell with bottom `NavigationBar` (**Explore**, **My Bookings**, **Profile**), app bar notifications bell, cart badge, profile avatar shortcut, `ActivePassBanner` + countdown, and automatic local alert scheduling via `NotificationService` + `ServerClock`.
- **`lib/screens/renter_explore_screen.dart`** — Renter discovery feed with `TopoHeader`, interactive `HubMap`, horizontal hub/section/category filter chips, hub-paused warning banner, and filtered `GearCard` list.
- **`lib/screens/selfie_capture_screen.dart`** — Front-camera capture screen that crops the captured selfie into a 480×480 JPEG and pops the `XFile` back to the caller.
- **`lib/screens/vendor_dashboard_screen.dart`** — Operations screen for vendors/staff combining `AdminReturnBanner`, `TopoHeader`, `VendorOverview`, quick buttons to **Manage gear** and **Scan pass**, CSV export action, and `VendorQueue`.
- **`lib/screens/vendor_scanner_screen.dart`** — Uses `mobile_scanner` to scan QR passes, parses `bookingId` from JSON or raw text, fetches the booking via `BookingService.getById()`, and renders `RentalHandoverSheet`.

---

### Widgets (`lib/widgets/` & `lib/widgets/dialogs/`)

#### Dialogs (`lib/widgets/dialogs/`)
- **`delete_gear_dialog.dart`** — Confirmation `AlertDialog` returning `true`/`false` before retiring gear.
- **`gear_editor_dialog.dart`** — Full gear add/edit dialog for admins (or condition/availability-only editor for vendors/staff), including category-aware specs, safety gear add-on pricing, and photo picker via `GearPhotoService`.
- **`hub_editor_dialog.dart`** — Create/edit hub dialog with OpenStreetMap Nominatim address autocomplete, interactive map pin selection (with offline fallback), coordinates, operating hours, and status selector.

#### General Widgets (`lib/widgets/`)
- **`active_pass_banner.dart`** — Tappable top banner showing the renter's active/paid pass and navigating to `/pass`.
- **`admin_return_banner.dart`** — Dark banner shown only to `admin` users when previewing Vendor or Renter screens, with a one-tap return to `/admin`.
- **`availability_badge.dart`** — Small pill displaying `AVAILABLE` or `SOLD OUT`.
- **`billing_unit_selector.dart`** — Accessible `SegmentedButton` toggling between `hourly` and `daily` billing.
- **`booking_manage_button.dart`** — Opens dialog to edit schedule/duration, extend/shorten an active rental, or cancel; calls `BookingService.previewChange()` then `applyChange()`.
- **`export_sales_dialog.dart`** — Lets vendors/admins preview and export bookings by Day, Month, Year, or All-Time as CSV (downloads to Android Downloads folder or copies to clipboard).
- **`fleet_drilldown_sheet.dart`** — Bottom sheet listing gears or bookings behind a tapped fleet metric or condition chip, opening `GearDetailsSheet` or `RentalHandoverSheet`.
- **`gear_card.dart`** — Renter catalog card with thumbnail, availability/condition badge, star rating, rates, **Add to Cart**, and **Reserve** button.
- **`gear_details_sheet.dart`** — Draggable modal bottom sheet showing full gear specs, condition, pricing, add-ons, reviews (`GearReviewsPanel`), and Reserve/Cart (or Edit in manage view) actions.
- **`gear_reviews_panel.dart`** — Streams and renders customer reviews for a gear item via `gearReviewServiceProvider`.
- **`gear_thumbnail.dart`** — Renders a gear photo via `localImageProvider` with a topographic green gradient + icon fallback.
- **`hub_chip.dart`** — Compact `ChoiceChip` used to filter hubs on the Explore screen.
- **`hub_map.dart`** — Renders OpenStreetMap (`flutter_map`) with hub markers colored by active/selected/closed status, falling back to `OfflineHubMap` in local mode.
- **`live_fleet_map_card.dart`** — Admin Overview interactive map displaying hubs and active rental locations (uses `renterLat`/`renterLng` if present, otherwise deterministic hub offset) with filter toggles.
- **`local_image_provider.dart`** — Helper returning `MemoryImage` for `data:image/jpeg;base64,...` URIs or `NetworkImage` for standard URLs.
- **`notifications_sheet.dart`** — Exports `NotificationsBellButton` (with unread badge) and `showNotificationsSheet()` bottom sheet with mark-all-as-read action.
- **`offline_hub_map.dart`** — Custom-painted Davao City map fallback supporting pin display and coordinate tapping when running offline/in local demo mode.
- **`order_receipt_modal.dart`** — Bottom sheet showing a full itemized receipt breakdown for any booking (`OrderReceipt` details, base vs. add-on amounts, payment method, total).
- **`pickup_time_chip.dart`** — Accessible `ChoiceChip` representing a selectable hourly pickup slot (`08:00`, etc.).
- **`profile_avatar.dart`** — Circular avatar rendering `localImageProvider(photoUrl)` or user initials on a light green background.
- **`profile_photo_picker.dart`** — Bottom sheet allowing users to capture a front-camera selfie (`/selfie`), pick from gallery, or remove their photo, compressing immediately via `CloudinarySelfieService`.
- **`rental_countdown.dart`** — Stateful 1-second ticker synchronized with `ServerClock` displaying remaining time (or `"Rental time has ended"`).
- **`rental_handover_sheet.dart`** — Vendor/staff handover UI (used inline by scanner or as bottom sheet from queue/drilldown) confirming pickup (`paid` -> `active`) or return (`active` -> `returned` with late-fee summary).
- **`review_action_button.dart`** — Streams the booking's review status; shows **Review rental** button or `★ X.X Reviewed` chip opening the 1–5 star review dialog.
- **`route_error_screen.dart`** — Minimal centered message screen for invalid GoRouter routes or auth errors.
- **`sales_calendar_section.dart`** — Interactive month/year calendar with daily revenue/order indicators and time-of-day filters (`All Day`, `Morning`, `Afternoon`, `Evening`).
- **`status_badge.dart`** — Color-coded pill displaying any `BookingStatus` label.
- **`stock_badge.dart`** — Small warning pill showing `"X left"` (red at ≤ 1, orange otherwise).
- **`topo_header.dart`** — Reusable pine-green gradient banner header layered with `TopoPainter`.
- **`topo_painter.dart`** — `CustomPainter` drawing subtle wavy topographic contour lines.
- **`vendor_metric_card.dart`** — Reusable KPI tile displaying a numeric value, label, and optional tap chevron.
- **`vendor_overview.dart`** — Vendor dashboard summary combining 4 tappable `FleetMetrics` cards, sales summary breakdown, and `SalesCalendarSection`.
- **`vendor_queue.dart`** — Streams `vendorBookingsProvider`, filters to `paid` and `active` bookings, and renders `VendorQueueCard` items.
- **`vendor_queue_card.dart`** — Actionable booking card in the vendor queue showing renter avatar, gear details, `StatusBadge`, and **Confirm Pickup** / **Confirm Return** button opening `RentalHandoverSheet`.

---

### Configured Project & Android/Firebase Files

- **`firestore.rules`**
  - **Role:** Server-side Firestore security rules (version 2) enforcing authentication, role-based access control, blacklist checks, field allowlists, data-type validation, and immutability.
  - **Key Rules:** Defines helpers (`signedIn`, `isOwner`, `isNotBlacklisted`, `userRole`, `isAdmin`, `isStaff`, `isVendor`) and protects `users`, `_clock`, `hubs`, `gear` (+ `gear/reviews`), `bookings`, `checkouts`, `reviews`, `rentals`, `vendorRevenue`, `test_inbox`, and `notifications`. Blocks deletes on `bookings`, `checkouts`, `reviews`, `vendorRevenue`, and `test_inbox`.

- **`pubspec.yaml`**
  - **Role:** Declares the Dart SDK (`^3.14.0`), Material design assets, and all app dependencies.
  - **Key Packages:** `flutter_riverpod` (state), `go_router` (routing), `firebase_core` / `firebase_auth` / `cloud_firestore` / `cloud_functions` / `firebase_messaging` (backend), `google_sign_in`, `flutter_local_notifications` + `timezone`, `flutter_map` + `latlong2`, `mobile_scanner` + `qr_flutter`, `camera` + `image_picker` + `image`, `flutter_stripe`, `intl`, `equatable`, `http`.

- **`android/settings.gradle.kts`**
  - **Role:** Bootstraps Gradle plugin management, locates the Flutter SDK from `local.properties`, and declares plugin versions (Flutter plugin loader `1.0.0`, Android Gradle Plugin `9.3.1`, Kotlin `2.4.20`, Google Services `4.4.4`).

- **`android/build.gradle.kts`**
  - **Role:** Root Android build script defining repositories (`google()`, `mavenCentral()`), shared build directory redirection to `../../build`, a compatibility dependency patch for `camera_android_camerax` (`androidx.concurrent:concurrent-futures:1.2.0`), and the `clean` task.

- **`android/app/build.gradle.kts`**
  - **Role:** App module Gradle config applying `com.android.application`, `com.google.gms.google-services`, and `dev.flutter.flutter-gradle-plugin`. Sets `applicationId = "ph.trailgear.app"`, `namespace = "com.example.trailgear_project"`, Java/Kotlin 17, NDK `30.0.16248370`, and core library desugaring (`desugar_jdk_libs:2.1.4`) required by `flutter_local_notifications`.

- **`android/gradle.properties`**
  - **Role:** Configures Gradle JVM memory (`-Xmx8G`), AndroidX (`android.useAndroidX=true`), disables incremental Kotlin compilation (`kotlin.incremental=false`), and keeps Flutter template flags (`android.newDsl=false`, `android.builtInKotlin=false`).

- **`android/app/src/main/AndroidManifest.xml`**
  - **Role:** Declares Android app label (`TrailGear`), launcher `MainActivity`, permissions (`INTERNET`, `CAMERA`, `POST_NOTIFICATIONS`, `RECEIVE_BOOT_COMPLETED`, `SCHEDULE_EXACT_ALARM`, `WAKE_LOCK`), scheduled notification receivers for boot recovery, and `PROCESS_TEXT` query intent.

- **`android/app/google-services.json`** *(metadata only — raw secrets omitted)*
  - **Role:** Links the Android app package **`ph.trailgear.app`** to Firebase project **`trailgear-914d0`** so the `com.google.gms.google-services` Gradle plugin injects Firebase initialization resources at build time.
  - **Configured Sections:** Project info (project ID, project number, storage bucket), 1 Android client entry matching `ph.trailgear.app`, OAuth client configuration (required for Google Sign-In), Firebase API key entry, and app invite / other-platform OAuth client configuration.

---

## 3. End-to-End Feature Traces

### (a) Login / Google Sign-In & Role Routing

```text
LoginScreen
  └─ taps Sign in / Register / Continue with Google
       └─ AuthService.signIn() / register() / signInWithGoogle()
            ├─ Firebase Auth authenticates user
            ├─ AuthService reads/creates users/{uid} (role, publicId, status)
            └─ Blocks deleted/blacklisted accounts (signs back out)
                 └─ authStateProvider & userProfileProvider emit updated state
                      └─ appRouterProvider calls router.refresh() -> redirect()
                           ├─ Missing username  ──> /complete-profile (CompleteProfileScreen)
                           ├─ role == 'admin'   ──> /admin (AdminDashboardScreen)
                           ├─ role == 'vendor' | 'staff' ──> /vendor (VendorDashboardScreen)
                           └─ role == 'renter'  ──> /renter (RenterDashboardScreen)
```

- **Key files in order:** `lib/screens/login_screen.dart` → `lib/services/auth_service.dart` → `lib/providers/auth_state_provider.dart` & `lib/providers/user_profile_provider.dart` → `lib/routing/app_router.dart` → `firestore.rules` (`match /users/{uid}`).

---

### (b) Renting Gear → QR Pass → Vendor Pickup & Return

```text
RenterExploreScreen -> GearCard -> BookingScreen (or CartScreen)
  └─ selects date, billing unit (hourly/daily), duration, pickup slot, add-ons
       └─ taps Book and pay -> BookingService.reserve() / reserveCart()
            ├─ Transaction validates active hub, rentable gear & occupiedSlots capacity
            ├─ Writes bookings/{id} (status: 'pending') & appends gear.occupiedSlots
            └─ PaymentService.payForBooking() / payForCheckout()
                 └─ BookingService._settleBookings()
                      ├─ Updates booking status: 'paid' & slot status: 'paid'
                      ├─ Writes test_inbox payment receipt & notifications doc
                      └─ Opens QrReceiptScreen (/pass) displaying offline QR JSON
                                          │
                                          ▼
VendorDashboardScreen -> VendorScannerScreen (or VendorQueueCard)
  └─ scans QR / taps queue item -> BookingService.getById() -> RentalHandoverSheet
       ├─ Pickup: Confirm Pickup -> BookingService.confirmPickup()
       │    ├─ Booking status: 'active', sets activatedAt/pickedUpAt, slot: 'active'
       │    └─ Logs pickup notification; renter's RentalCountdown & local alerts start
       └─ Return: Confirm Return -> BookingService.returnRental()
            ├─ Booking status: 'returned', computes late fee (>15 min grace)
            ├─ Removes slot from gear.occupiedSlots
            └─ Writes test_inbox return receipt, vendorRevenue/{bookingId}, notification
```

- **Key files in order:** `lib/screens/booking_screen.dart` (or `cart_screen.dart`) → `lib/services/booking_service.dart` → `lib/services/payment_service.dart` → `lib/screens/qr_receipt_screen.dart` → `lib/screens/vendor_scanner_screen.dart` / `lib/widgets/vendor_queue_card.dart` → `lib/widgets/rental_handover_sheet.dart` → `firestore.rules` (`bookings`, `checkouts`, `gear`, `test_inbox`, `vendorRevenue`, `notifications`).

---

### (c) Submitting a Review & Updating Fleet Metrics

```text
RenterBookingsScreen (for a 'returned' booking)
  └─ ReviewActionButton -> _ReviewDialog (1–5 stars + optional comment)
       └─ GearReviewService.saveReview(bookingId, rating, text)
            └─ Atomic Firestore transaction:
                 ├─ Validates renterUid owns booking & booking.status == 'returned'
                 ├─ Writes reviews/{bookingId} (rating, text/comment, timestamps)
                 ├─ Updates gear/{gearId} (reviewCount, ratingTotal, ratingAvg, rating)
                 └─ Updates bookings/{bookingId} (reviewed: true, rating)
                      │
                      ▼
Live UI & Fleet Metrics Update Automatically:
  ├─ GearCard / GearDetailsSheet / GearReviewsPanel reflect new rating instantly
  ├─ VendorOverview / AdminDashboardScreen watch gearProvider + vendorBookingsProvider
  └─ FleetMetrics.compute() & SalesSummary.fromBookings() recalculate counts in real time
```

- **Key files in order:** `lib/screens/renter_bookings_screen.dart` → `lib/widgets/review_action_button.dart` → `lib/services/gear_review_service.dart` → `firestore.rules` (`reviews`, `gear` rating fields, `bookings` reviewed fields) → `lib/widgets/gear_reviews_panel.dart` / `lib/providers/gear_provider.dart` → `lib/utils/fleet_metrics.dart` → `lib/widgets/vendor_overview.dart` & `lib/screens/admin_dashboard_screen.dart`.
