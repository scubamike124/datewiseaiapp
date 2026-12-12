import { createPrivateKey, sign } from 'node:crypto';

export function appleToken({ keyId, issuer, privateKey, bundleId, now = Date.now() }) {
  const key = createPrivateKey(privateKey.replaceAll('\\n', '\n'));
  if (key.asymmetricKeyType !== 'ec' || key.asymmetricKeyDetails?.namedCurve !== 'prime256v1') {
    throw new Error('Apple API key must use P-256');
  }
  const encode = (value) => Buffer.from(JSON.stringify(value)).toString('base64url');
  const issued = Math.floor(now / 1000);
  const data = encode({ alg: 'ES256', kid: keyId, typ: 'JWT' }) + '.' +
    encode({ iss: issuer, iat: issued, exp: issued + 300, aud: 'appstoreconnect-v1',
      ...(bundleId ? { bid: bundleId } : {}) });
  return data + '.' + sign('sha256', Buffer.from(data), {
    key, dsaEncoding: 'ieee-p1363',
  }).toString('base64url');
}

