const { spawnSync } = require('node:child_process');

process.env.GCLOUD_PROJECT = 'demo-trailgear';
process.env.TRAILGEAR_AUTH_EMULATOR_PORT = '9199';
process.env.TRAILGEAR_FIRESTORE_EMULATOR_PORT = '8180';
process.env.TRAILGEAR_FUNCTIONS_EMULATOR_PORT = '5101';
process.env.FIREBASE_AUTH_EMULATOR_HOST = '127.0.0.1:9199';
process.env.FIRESTORE_EMULATOR_HOST = '127.0.0.1:8180';
process.env.FUNCTIONS_EMULATOR_HOST = '127.0.0.1:5101';

function run(args) {
  const result = spawnSync(process.execPath, args, {
    stdio: 'inherit',
    env: process.env,
  });
  if (result.error) throw result.error;
  if (result.status !== 0) process.exit(result.status || 1);
}

run(['scripts/seed-emulator-demo.cjs']);
run([
  '--test',
  'test/booking-lifecycle.test.cjs',
  'test/firestore-emulator.test.cjs',
]);
