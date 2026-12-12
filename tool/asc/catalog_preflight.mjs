import { appleToken } from './apple_api_token.mjs';

const bundle = process.env.APPLE_BUNDLE_ID;
const products = (process.env.APPLE_PRODUCT_IDS ?? '').split(',').map((id) => id.trim()).filter(Boolean);
const identifier = /^[a-zA-Z0-9][a-zA-Z0-9._-]{0,99}$/;
const origin = 'https://api.appstoreconnect.apple.com';

async function list(path, token, filters = {}) {
  const records = [];
  let url = new URL(path, origin);
  url.search = new URLSearchParams({ ...filters, limit: '100' });
  for (let page = 0; page < 10; page++) {
    if (url.origin !== origin || url.pathname !== path || url.username || url.password) {
      throw new Error('Apple catalog returned an unexpected pagination URL');
    }
    const response = await fetch(url, {
      headers: { Authorization: 'Bearer ' + token },
      redirect: 'error',
      signal: AbortSignal.timeout(15000),
    });
    if (!response.ok) throw new Error('Apple catalog lookup returned HTTP ' + response.status);
    const data = await response.json();
    records.push(...data.data);
    if (!data.links?.next) return records;
    url = new URL(data.links.next, url);
  }
  throw new Error('Apple catalog exceeded the pagination limit');
}

try {
  if (!identifier.test(bundle ?? '') || !products.length || products.length > 20 ||
      products.some((id) => !identifier.test(id))) {
    throw new Error('Set the app bundle ID and up to 20 subscription product IDs');
  }
  const { ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8 } = process.env;
  if (!ASC_KEY_ID || !ASC_ISSUER_ID || !ASC_KEY_P8) {
    throw new Error('Existing App Store Connect API credentials are unavailable');
  }
  const token = appleToken({ keyId: ASC_KEY_ID, issuer: ASC_ISSUER_ID, privateKey: ASC_KEY_P8 });
  try {
    const identifiers = await list('/v1/bundleIds', token, { 'filter[identifier]': bundle });
    const registered = identifiers.some((item) => item.attributes?.identifier === bundle);
    console.log('::notice title=Apple catalog::Bundle ID visible to this key: ' + registered);
  } catch (error) {
    const status = /^Apple catalog lookup returned HTTP (\d+)$/.exec(error.message)?.[1];
    console.log('::notice title=Apple catalog::Bundle ID lookup unavailable' + (status ? ' (HTTP ' + status + ')' : ''));
  }
  const apps = await list('/v1/apps', token, { 'filter[bundleId]': bundle });
  const app = apps.find((item) => item.attributes?.bundleId === bundle && /^\d+$/.test(item.id));
  if (app) console.log('::notice title=Apple catalog::App record found for ' + bundle);
  if (!app) throw new Error('No App Store Connect app record matches the requested bundle');
  const groups = await list('/v1/apps/' + app.id + '/subscriptionGroups', token);
  const catalog = new Map();
  for (const group of groups) {
    const entries = await list('/v1/subscriptionGroups/' + encodeURIComponent(group.id) + '/subscriptions', token);
    for (const item of entries) catalog.set(item.attributes.productId, item.attributes.state);
  }
  for (const product of products) {
    const state = catalog.get(product);
    console.log('::notice title=Apple catalog::' + product + ': ' + (/^[A-Z_]+$/.test(state ?? '') ? state : state ? 'configured' : 'missing'));
    if (!state) process.exitCode = 1;
  }
} catch (error) {
  const message = /^(Apple catalog|Existing App Store Connect|No App Store Connect|Set the app)/.test(error.message)
    ? error.message : 'Apple catalog check could not complete';
  console.error('::error title=Apple catalog::' + message);
  process.exitCode = 1;
}
