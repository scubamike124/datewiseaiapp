import assert from 'node:assert/strict';
import { generateKeyPairSync, verify as verifySignature } from 'node:crypto';
import { test } from 'node:test';
import { recoverSandbox } from './sandbox_entitlement.mjs';
import { appleToken } from './apple_api_token.mjs';

const { publicKey, privateKey } = generateKeyPairSync('ec', { namedCurve: 'prime256v1' });
const now = 1797030000000;
const inputs = {
  keyId: 'TESTKEY123', issuer: '00000000-0000-0000-0000-000000000001',
  privateKey: privateKey.export({ format: 'pem', type: 'pkcs8' }), transactionId: '123456789',
  bundleId: 'com.example.app', productId: 'example_monthly', now,
};

test('Apple API token is a verifiable ES256 token scoped to one app', () => {
  const [header, payload, signature] = appleToken(inputs).split('.');
  const claims = JSON.parse(Buffer.from(payload, 'base64url'));
  assert.equal(claims.bid, inputs.bundleId);
  assert.equal(claims.exp - claims.iat, 300);
  assert.equal(verifySignature('sha256', Buffer.from(header + '.' + payload),
    { key: publicKey, dsaEncoding: 'ieee-p1363' }, Buffer.from(signature, 'base64url')), true);
});

test('only a current verified Sandbox transaction is selected', async () => {
  let requests = 0;
  const result = await recoverSandbox({
    ...inputs,
    fetcher: async (url, options) => {
      requests++;
      assert.equal(url.href, 'https://api.storekit-sandbox.apple.com/inApps/v1/subscriptions/123456789?status=1');
      assert.equal(options.redirect, 'error');
      return Response.json({ data: [{ lastTransactions: [
        { status: 5, signedTransactionInfo: 'revoked' },
        { status: 1, signedTransactionInfo: 'invalid' },
        { status: 1, signedTransactionInfo: 'production' },
        { status: 1, signedTransactionInfo: 'current' },
      ] }] });
    },
    verify: async (signed, config) => {
      assert.notEqual(signed, 'revoked');
      assert.equal(config.APPLE_BUNDLE_ID, inputs.bundleId);
      assert.equal(config.APPLE_PRODUCT_ID, inputs.productId);
      assert.equal(config.EXPIRY_LEEWAY_MINUTES, 0);
      if (signed === 'invalid') return { code: 'SUBSCRIPTION_INVALID' };
      return { tx: { environment: signed === 'current' ? 'Sandbox' : 'Production', expiresDate: now + 60000 } };
    },
  });
  assert.equal(requests, 1);
  assert.equal(result, 'current');
});

test('missing lookup input fails before network access', async () => {
  await assert.rejects(recoverSandbox({
    ...inputs, transactionId: '', fetcher: () => assert.fail('unexpected network request'),
  }), /Sandbox transaction ID/);
});
