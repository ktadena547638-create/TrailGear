const fs = require('node:fs');
const path = require('node:path');

const secretPath = path.resolve(__dirname, '../.secret.local');
const demoSecrets = [
  'STRIPE_SECRET_KEY=demo-only-not-a-stripe-key',
  'STRIPE_WEBHOOK_SECRET=demo-only-not-a-webhook-secret',
  'CLOUDINARY_API_SECRET=demo-only-not-a-cloudinary-secret',
].join('\n');

function assertDemoSecrets(contents) {
  if (contents.replace(/\r\n/g, '\n').trim() !== demoSecrets) {
    throw new Error(
      'Refusing to use functions/.secret.local: it must contain only the generated emulator placeholders. Move real or custom secrets out of this file before starting the demo.',
    );
  }
}

try {
  const contents = fs.readFileSync(secretPath, 'utf8');
  assertDemoSecrets(contents);
  console.log('Verified emulator-only placeholder secrets.');
} catch (error) {
  if (error.code !== 'ENOENT') throw error;
  try {
    fs.writeFileSync(secretPath, `${demoSecrets}\n`, { flag: 'wx' });
  } catch (writeError) {
    if (writeError.code !== 'EEXIST') throw writeError;
    assertDemoSecrets(fs.readFileSync(secretPath, 'utf8'));
  }
  console.log('Created emulator-only placeholder secrets.');
}
