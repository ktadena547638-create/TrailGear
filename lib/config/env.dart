// Reads compile-time environment flags for Firebase, Stripe, and local emulators.
class Env {
  const Env._();

  // Firebase project settings passed via --dart-define at build time.
  static const firebaseApiKey = String.fromEnvironment('FIREBASE_API_KEY');
  static const firebaseAppId = String.fromEnvironment('FIREBASE_APP_ID');
  static const firebaseMessagingSenderId = String.fromEnvironment(
    'FIREBASE_MESSAGING_SENDER_ID',
  );
  static const firebaseProjectId = String.fromEnvironment(
    'FIREBASE_PROJECT_ID',
  );
  static const firebaseAuthDomain = String.fromEnvironment(
    'FIREBASE_AUTH_DOMAIN',
  );
  static const firebaseStorageBucket = String.fromEnvironment(
    'FIREBASE_STORAGE_BUCKET',
  );
  // Stripe publishable key for live card payments.
  static const stripePublishableKey = String.fromEnvironment(
    'STRIPE_PUBLISHABLE_KEY',
  );
  // Cloudinary cloud name and unsigned upload preset for profile and gear photos.
  static const cloudinaryCloudName = String.fromEnvironment(
    'CLOUDINARY_CLOUD_NAME',
    defaultValue: 'nysm8vph',
  );
  static const cloudinaryUploadPreset = String.fromEnvironment(
    'CLOUDINARY_UPLOAD_PRESET',
    defaultValue: 'trailgear_unsigned',
  );
  // Enables mock payments by default unless disabled for live Stripe testing.
  static const simulatePayments = bool.fromEnvironment(
    'SIMULATE_PAYMENTS',
    defaultValue: true,
  );
  // Switches Firebase services to local emulators when true.
  static const useFirebaseEmulators = bool.fromEnvironment(
    'FIREBASE_USE_EMULATORS',
    defaultValue: false,
  );
  static const firebaseEmulatorHost = String.fromEnvironment(
    'FIREBASE_EMULATOR_HOST',
    defaultValue: 'localhost',
  );
  static const isLocalMode = useFirebaseEmulators;
  // Always simulate payments when running against local emulators.
  static const useSimulatedPayments = simulatePayments || useFirebaseEmulators;
  // Default ports for local Firebase emulators.
  static const authEmulatorPort = int.fromEnvironment(
    'FIREBASE_AUTH_EMULATOR_PORT',
    defaultValue: 9099,
  );
  static const firestoreEmulatorPort = int.fromEnvironment(
    'FIREBASE_FIRESTORE_EMULATOR_PORT',
    defaultValue: 8080,
  );
  static const functionsEmulatorPort = int.fromEnvironment(
    'FIREBASE_FUNCTIONS_EMULATOR_PORT',
    defaultValue: 5001,
  );
  static const storageEmulatorPort = int.fromEnvironment(
    'FIREBASE_STORAGE_EMULATOR_PORT',
    defaultValue: 9199,
  );
}
