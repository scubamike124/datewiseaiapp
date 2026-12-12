// Read-only incident triage. Never print Cloudflare response bodies or log fields.
const account = process.env.CLOUDFLARE_ACCOUNT_ID;
const token = process.env.CLOUDFLARE_API_TOKEN;
if (!account || !token) throw new Error('Protected Cloudflare credentials unavailable');

const api = 'https://api.cloudflare.com/client/v4/accounts/' + encodeURIComponent(account);
const script = 'datewise-coach-staging';
const headers = { Authorization: 'Bearer ' + token, 'Content-Type': 'application/json' };

async function cloudflare(path, body, label) {
  const response = await fetch(api + path, {
    headers,
    ...(body ? { method: 'POST', body: JSON.stringify(body) } : {}),
    redirect: 'error',
    signal: AbortSignal.timeout(15000),
  });
  const data = await response.json();
  if (!response.ok || data.success !== true) {
    const codes = (data.errors ?? []).map(({ code }) => Number(code)).filter(Number.isFinite);
    console.log('::notice title=Cloudflare diagnostic access::' + label + ' HTTP ' + response.status + ' API codes ' + codes.join(','));
    return null;
  }
  return data.result;
}

const settings = await cloudflare('/workers/scripts/' + script + '/settings', undefined, 'staging script settings');
if (settings) {
  const binding = (settings.bindings ?? []).find((item) => item.name === 'USAGE_GUARD');
  const expected = binding?.type === 'durable_object_namespace' && binding.class_name === 'UsageGuard';
  const external = Boolean(binding?.script_name && binding.script_name !== script);
  console.log('::notice title=Deployed staging guard::USAGE_GUARD listed: ' + Boolean(binding)
    + '; expected Durable Object class: ' + expected + '; points to another Worker: ' + external);
  const logs = settings.observability?.logs?.enabled ?? settings.observability?.enabled;
  console.log('::notice title=Staging telemetry settings::Workers Logs enabled: ' + (logs ?? 'unknown'));
}

// The owner reproduced the outage at 11:56 Pacific (19:56 UTC).
const start = Date.parse('2026-12-12T19:53:00Z');
const end = Date.parse('2026-12-12T20:00:00Z');
const base = { key: '$metadata.service', operation: 'eq', type: 'string', value: script };
for (const code of [
  'SERVICE_BUDGET_EXHAUSTED', 'SUBSCRIPTION_REQUIRED', 'SUBSCRIPTION_INVALID',
  'SUBSCRIPTION_EXPIRED', 'GUARD_UNAVAILABLE', 'Workers AI error', 'RATE_LIMITED',
]) {
  const result = await cloudflare('/workers/observability/telemetry/query', {
    queryId: 'datewise-read-only-incident',
    timeframe: { from: start, to: end },
    view: 'calculations',
    parameters: {
      filters: [base, { key: '$metadata.message', operation: 'includes', type: 'string', value: code }],
      calculations: [{ operator: 'count' }],
    },
  }, 'staging telemetry query');
  if (!result) {
    process.exitCode = 1;
    break;
  }
  const count = (result.calculations ?? []).flatMap((item) => item.aggregates ?? [])
    .reduce((total, item) => total + (Number(item.count) || 0), 0);
  console.log('::notice title=Staging telemetry::' + code + ' matched events (19:53–20:00 UTC): ' + count);
}
