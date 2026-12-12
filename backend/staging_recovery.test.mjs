import { test } from 'node:test';
import assert from 'node:assert/strict';
import worker from './worker.js';
import { fakeAi, fakeDoNamespace } from './test/helpers.mjs';

const host = 'https://datewise-coach-staging.test.workers.dev';
const secret = `${Date.now() + 60_000}.${'a'.repeat(64)}`;
const config = {
  BOUNDED_STAGING_QA: '1', STAGING_PROBE_TOKEN: secret,
  REQUIRE_SUBSCRIPTION: '1', LEGACY_CLIENTS: '0',
  FAIL_OPEN_PER_SUBSCRIBER: '0', FAIL_OPEN_PER_ISOLATE: '0',
  DAILY_NEURON_BUDGET: '1000', SANDBOX_NEURON_BUDGET: '1000', SANDBOX_DAILY_LIMIT: '40',
};

async function post(url, env, credential = secret, body) {
  const pending = [];
  const response = await worker.fetch(new Request(url, {
    method: 'POST',
    headers: { 'X-DateWise-Staging-Probe': credential, 'Content-Type': 'application/json' },
    body,
  }), env, { waitUntil: (p) => pending.push(p) });
  const text = await response.text();
  await Promise.all(pending);
  return { status: response.status, text };
}

test('staging probe isolates its credential from production, normal chat and expired credentials', async () => {
  const AI = fakeAi();
  const env = { ...config, AI, USAGE_GUARD: fakeDoNamespace() };
  for (const [url, vars, credential] of [
    [host, { ...env, BOUNDED_STAGING_QA: '0' }, secret],
    ['https://datewise-photo-coach.test.workers.dev', env, secret],
    [host, env, `${Date.now() + 60_000}.${'b'.repeat(64)}`],
    [host, { ...env, STAGING_PROBE_TOKEN: `${Date.now() - 1000}.${'a'.repeat(64)}` }, secret],
  ]) {
    assert.equal((await post(url + '/__staging/coach?turn=0', vars, credential)).status, 404);
  }
  const app = await post(host + '/', env, secret, '{"coachId":"ava","messages":[{"role":"user","content":"Hello"}]}');
  assert.equal(app.status, 403);
  assert.equal(JSON.parse(app.text).code, 'SUBSCRIPTION_REQUIRED');
  assert.equal(AI.calls.length, 0);
});

test('real guard implementation distinguishes exhausted budget from unavailable storage before inference', async () => {
  const AI = fakeAi();
  for (const [ns, daily, expected] of [
    [fakeDoNamespace({ fail: true }), '1000', 'GUARD_UNAVAILABLE'],
    [fakeDoNamespace(), '1', 'SERVICE_BUDGET_EXHAUSTED'],
  ]) {
    const env = { ...config, AI, DAILY_NEURON_BUDGET: daily, USAGE_GUARD: ns };
    for (const endpoint of ['/__staging/guard', '/__staging/coach?turn=0']) {
      const response = await post(host + endpoint, env);
      assert.equal(response.status, 503);
      const wanted = endpoint.endsWith('/guard') && expected === 'SERVICE_BUDGET_EXHAUSTED'
        ? 'INSUFFICIENT_TEST_HEADROOM' : expected;
      assert.equal(JSON.parse(response.text).code, wanted);
    }
  }
  assert.equal(AI.calls.length, 0);
  const exhausted = { ...config, AI, DAILY_NEURON_BUDGET: '1', USAGE_GUARD: fakeDoNamespace() };
  await exhausted.USAGE_GUARD.get('global').fetch('https://guard/budget', {
    method: 'POST',
    body: JSON.stringify({ now: Date.now(), neurons: 1, daily: 1, monthly: 0 }),
  });
  const exact = await post(host + '/__staging/guard', exhausted);
  assert.equal(JSON.parse(exact.text).code, 'SERVICE_BUDGET_EXHAUSTED');
});

test('a failed provider call consumes the fixture slot, including parallel replay', async () => {
  const AI = fakeAi(() => { throw new Error('Provider unavailable'); });
  const env = { ...config, AI, USAGE_GUARD: fakeDoNamespace() };
  const path = host + '/__staging/coach?turn=0';
  const results = await Promise.all([post(path, env), post(path, env)]);
  assert.deepEqual(results.map((result) => result.status).sort(), [409, 502]);
  assert.equal((await post(path, env)).status, 409);
  assert.equal(AI.calls.length, 1);
});

test('ten authenticated fixture requests use the bounded model route and redact usage log identity', async () => {
  const AI = fakeAi();
  const env = { ...config, AI, ID_HASH_SALT: 'long-enough-isolated-test-salt', USAGE_GUARD: fakeDoNamespace() };
  const logs = [];
  const previous = console.log;
  console.log = (...args) => logs.push(args[0]);
  try {
    const check = await post(host + '/__staging/guard', env);
    assert.equal(check.status, 200);
    assert.equal(JSON.parse(check.text).needed, 870);
    for (let turn = 0; turn < 10; turn++) {
      const res = await post(host + '/__staging/coach?turn=' + turn, env);
      assert.equal(res.status, 200);
      assert.match(res.text, /data: \[DONE\]/);
    }
    assert.equal((await post(host + '/__staging/coach?turn=0', env)).status, 409);
  } finally {
    console.log = previous;
  }
  assert.equal(AI.calls.length, 10);
  for (const { model, input } of AI.calls) {
    assert.equal(model, '@cf/meta/llama-3.3-70b-instruct-fp8-fast');
    assert.equal(input.max_tokens, 160);
  }
  assert.equal(logs.length, 10);
  for (const line of logs) {
    const event = JSON.parse(line);
    for (const key of Object.keys(event)) {
      assert.ok(['event', 'v', 'kind', 'outcome', 'scope', 'phase', 'reserve', 'neurons'].includes(key), key);
    }
  }
});

test('a used-up staging allowance says which allowance and when it refills; storage failure says so', async () => {
  const AI = fakeAi();
  const env = { ...config, AI, DAILY_NEURON_BUDGET: '1', USAGE_GUARD: fakeDoNamespace() };
  const response = await post(host + '/__staging/coach?turn=1', env);
  assert.equal(response.status, 503);
  const body = JSON.parse(response.text);
  assert.equal(body.code, 'SERVICE_BUDGET_EXHAUSTED');
  assert.equal(body.reason, 'daily');
  const now = new Date();
  assert.equal(body.resetAt, Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate() + 1));
  const down = await post(host + '/__staging/coach?turn=2', { ...env, DAILY_NEURON_BUDGET: '1000', USAGE_GUARD: fakeDoNamespace({ fail: true }) });
  assert.equal(JSON.parse(down.text).reason, 'guard_error');
  assert.equal(AI.calls.length, 0);
});

test('bounded staging QA charges the measured usage, not the worst-case reservation', async () => {
  const AI = fakeAi();
  const env = { ...config, AI, USAGE_GUARD: fakeDoNamespace() };
  const response = await post(host + '/__staging/coach?turn=3', env);
  assert.equal(response.status, 200);
  const remaining = await post(host + '/__staging/guard', env);
  const { remaining: left, needed } = JSON.parse(remaining.text);
  const reserve = needed / 10;
  assert.ok(1000 - left < reserve, `charged ${1000 - left}, reservation ${reserve}`);
});
