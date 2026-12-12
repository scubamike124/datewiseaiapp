// Refresh a genuinely Apple-signed test transaction in memory. Never print it.
import { appleToken } from './apple_api_token.mjs';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { checkEntitlement, guardConfig } from '../../backend/cost_guard.js';

export async function recoverSandbox({
  keyId, issuer, privateKey, transactionId, bundleId, productId, fetcher = fetch,
  verify = checkEntitlement, now = Date.now(),
}) {
  if (!/^[A-Z0-9]{10}$/.test(keyId ?? '') ||
      !/^[0-9a-f-]{36}$/i.test(issuer ?? '') ||
      !/^[0-9]{6,32}$/.test(transactionId ?? '') || !privateKey || !bundleId || !productId) {
    throw new Error('Existing Sandbox entitlement unavailable. App Store Server API key, issuer, and Sandbox transaction ID are required for recovery.');
  }
  const url = new URL('/inApps/v1/subscriptions/' + transactionId, 'https://api.storekit-sandbox.apple.com');
  url.searchParams.set('status', '1');
  const response = await fetcher(url, {
    headers: { Authorization: 'Bearer ' + appleToken({ keyId, issuer, privateKey, bundleId, now }) },
    redirect: 'error',
    signal: AbortSignal.timeout(15000),
  });
  if (!response.ok) throw new Error('Apple Sandbox subscription lookup returned HTTP ' + response.status);
  const data = await response.json();
  const candidates = (data.data ?? []).flatMap((group) => group.lastTransactions ?? []);
  const config = guardConfig({
    ALLOW_SANDBOX: '1', APPLE_BUNDLE_ID: bundleId, APPLE_PRODUCT_ID: productId,
    EXPIRY_LEEWAY_MINUTES: '0', BILLING_GRACE_DAYS: '0',
  });
  let best;
  for (const item of candidates) {
    if (item.status !== 1 || typeof item.signedTransactionInfo !== 'string') continue;
    const { tx, code } = await verify(item.signedTransactionInfo, config, now);
    if (!code && tx?.environment === 'Sandbox' && Number(tx.expiresDate) > now &&
        (!best || Number(tx.expiresDate) > best.expiresDate)) {
      best = { signed: item.signedTransactionInfo, expiresDate: Number(tx.expiresDate) };
    }
  }
  if (!best) throw new Error('Apple did not return a current, verified Sandbox subscription for the requested app and product');
  return best.signed;
}

async function runDateWise() {
  let signed = process.env.DW_TEST_JWS || undefined;
  const bundleId = 'com.datewise.datewiseAi';
  const productId = 'datewise_premium_monthly';
  if (signed) {
    const { tx, code } = await checkEntitlement(signed, guardConfig({
      ALLOW_SANDBOX: '1', APPLE_BUNDLE_ID: bundleId, APPLE_PRODUCT_ID: productId,
      EXPIRY_LEEWAY_MINUTES: '0', BILLING_GRACE_DAYS: '0',
    }), Date.now());
    signed = !code && tx?.environment === 'Sandbox' ? signed : undefined;
  }
  signed ??= await recoverSandbox({
    bundleId, productId, keyId: process.env.APPLE_IAP_KEY_ID,
    issuer: process.env.APPLE_IAP_ISSUER_ID, privateKey: process.env.APPLE_IAP_KEY_P8,
    transactionId: process.env.APPLE_SANDBOX_TRANSACTION_ID,
  });
  if (process.env.AVA_HEADROOM_VERIFIED !== 'true') {
    console.log('::notice title=DateWise Sandbox::A fresh Apple-signed Sandbox transaction was verified. Inference is disabled for this run.');
    return;
  }
  const { APPLE_IAP_KEY_ID, APPLE_IAP_ISSUER_ID, APPLE_IAP_KEY_P8, APPLE_SANDBOX_TRANSACTION_ID,
    ...childEnv } = process.env;
  const script = fileURLToPath(new URL('../live/ava_audio_smoke.py', import.meta.url));
  const result = spawnSync('python3', [script], {
    env: { ...childEnv, DW_TEST_JWS: signed }, stdio: 'inherit', timeout: 190000,
  });
  if (result.error) throw new Error('Ava pipeline process could not complete');
  process.exitCode = result.status ?? 1;
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  try {
    await runDateWise();
  } catch (error) {
    // Only our explicit, static messages and HTTP status are safe to log.
    const message = /^(Existing Sandbox entitlement unavailable\.|Apple Sandbox subscription lookup returned HTTP \d+$|Apple did not return a current, verified Sandbox subscription)/.test(error.message)
      ? error.message : 'Apple Sandbox recovery failed before inference';
    console.error('::error title=DateWise Sandbox::' + message);
    process.exitCode = 1;
  }
}
