const admin = require('firebase-admin');

async function main() {
  const uid = process.argv[2];
  if (!uid) {
    throw new Error('Usage: npm run set-vendor-role -- <firebase-auth-uid>');
  }
  admin.initializeApp({ credential: admin.credential.applicationDefault() });
  const user = await admin.auth().getUser(uid);
  await admin.auth().setCustomUserClaims(uid, {
    ...(user.customClaims || {}),
    role: 'vendor',
  });
  console.log(`Vendor role assigned to ${uid}. Ask the user to sign in again.`);
  await admin.app().delete();
}

main().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
