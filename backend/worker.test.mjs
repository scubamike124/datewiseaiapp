// Offline checks for worker.js against a fake Workers AI binding (no network, no Cloudflare account):
//   node --test backend/worker.test.mjs
// They pin what the 2026-11-20 model retirement broke: every model the Worker calls is still in the catalogue,
// and coach chat and both photo paths still send the same inputs and read the same `response` field.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';
import worker, { SUBSCRIBER_PHOTO_NEURONS } from './worker.js';
import { _setTrustedRootsForTests } from './cost_guard.js';
import { fakeDoNamespace, makePki, txPayload } from './test/helpers.mjs';

// chat-v7: every AI path goes through the cost guard (an in-memory Durable
// Object here). These requests carry a subscription token signed by a
// throwaway test PKI.
const pki = await makePki();
_setTrustedRootsForTests([pki.rootSha256]);
const JWS = await pki.sign(txPayload());

// Retired on 2026-11-20 (https://developers.cloudflare.com/changelog/post/2026-11-05-planned-model-deprecations/)
// and earlier (llama-3.1-8b-instruct, 2026-05-30). Requests to them now fail with HTTP 410.
const RETIRED = [
  '@cf/meta/llama-3.1-8b-instruct-fp8',
  '@cf/meta/llama-3.1-8b-instruct',
  '@cf/meta/llama-3.2-1b-instruct',
  '@cf/meta/llama-3.2-3b-instruct',
  '@cf/qwen/qwen3-30b-a3b-fp8',
  '@cf/zai-org/glm-5.3-flash',
];
const TEXT_MODEL = '@cf/meta/llama-3.3-70b-instruct-fp8-fast';
const VISION_MODEL = '@cf/meta/llama-3.2-11b-vision-instruct';

// A 1x1 PNG.
const PNG_BASE64 =
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==';

function fakeEnv(reply) {
  const calls = [];
  return {
    calls,
    env: {
      AI: {
        async run(model, input) {
          calls.push({ model, input });
          return reply(model, input);
        },
      },
      USAGE_GUARD: fakeDoNamespace(),
      DAILY_NEURON_BUDGET: '1000000',
    },
  };
}

const post = (body) =>
  new Request('https://example.workers.dev/', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', Origin: 'https://datewiseai.com', 'X-DateWise-Entitlement': JWS },
    body: JSON.stringify(body),
  });

const ANALYSIS = {
  overallScore: 7,
  verdict: 'KEEP',
  headline: 'Warm smile, good light.',
  matchRateDelta: 12,
  dimensions: [],
  tips: ['Try a little more headroom.'],
};

test('no retired model is referenced anywhere in worker.js', () => {
  const src = readFileSync(new URL('./worker.js', import.meta.url), 'utf8');
  for (const id of RETIRED) assert.ok(!src.includes(`'${id}'`), `${id} is retired`);
  assert.ok(src.includes(`'${TEXT_MODEL}'`));
  assert.ok(src.includes(`'${VISION_MODEL}'`));
});

test('GET ?version names the fix', async () => {
  const res = await worker.fetch(new Request('https://example.workers.dev/?version'), fakeEnv(() => ({})).env);
  const body = await res.json();
  assert.equal(body.version, 'chat-v7-cost-guard');
});

test('GET ?agree=1 never runs the model unless ALLOW_AGREE is "1"', async () => {
  for (const extra of [{}, { ALLOW_AGREE: '0' }, { ALLOW_AGREE: 'true' }]) {
    const f = fakeEnv(() => ({ response: 'ok' }));
    const res = await worker.fetch(new Request('https://example.workers.dev/?agree=1'), { ...f.env, ...extra });
    assert.equal(res.status, 405);
    assert.equal(f.calls.length, 0, `model called with ${JSON.stringify(extra)}`);
  }
  // Opt-in for a new account's one-time licence acceptance still works.
  const f = fakeEnv(() => ({ response: 'ok' }));
  const res = await worker.fetch(new Request('https://example.workers.dev/?agree=1'), { ...f.env, ALLOW_AGREE: '1' });
  assert.equal(res.status, 200);
  assert.equal(f.calls.length, 1);
});

test('the committed configs never set ALLOW_AGREE', () => {
  assert.ok(!readFileSync(new URL('./wrangler.toml', import.meta.url), 'utf8').includes('ALLOW_AGREE'));
});

function checkPrivateApiHeaders(res) {
  const expected = {
    'Cache-Control': 'no-store',
    'Strict-Transport-Security': 'max-age=31536000',
    'Content-Security-Policy': "default-src 'none'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'",
    'X-Content-Type-Options': 'nosniff',
    'X-Frame-Options': 'DENY',
    'Referrer-Policy': 'no-referrer',
    'Permissions-Policy': 'camera=(), microphone=(), geolocation=()',
  };
  for (const [key, value] of Object.entries(expected)) {
    assert.equal(res.headers.get(key), value, key);
  }
}

test('API privacy headers cover JSON, preflight, auth errors and notification responses', async () => {
  for (const [method, path, status] of [
    ['GET', '/?version', 200],
    ['OPTIONS', '/', 204],
    ['POST', '/photo', 403],
    ['POST', '/apple/notifications', 404],
  ]) {
    const req = new Request('https://example.test' + path, {
      method, headers: { Origin: 'https://datewiseai.com' },
    });
    const res = await worker.fetch(req, { AI: {} });
    assert.equal(res.status, status);
    checkPrivateApiHeaders(res);
    if (method === 'OPTIONS') {
      assert.equal(res.headers.get('Access-Control-Allow-Origin'), 'https://datewiseai.com');
      assert.match(res.headers.get('Access-Control-Allow-Headers'), /X-DateWise-Entitlement, X-DateWise-Owner/);
    }
  }
});

test('coach chat streams from the text model and forwards the SSE body unchanged', async () => {
  const sse = 'data: {"response":"Hola"}\n\ndata: {"response":"!"}\n\ndata: [DONE]\n\n';
  const f = fakeEnv((model, input) => {
    assert.equal(input.stream, true);
    return new Response(sse).body;
  });
  const res = await worker.fetch(post({ tier: 'free', messages: [{ role: 'user', content: 'hi' }] }), f.env);
  assert.equal(res.status, 200);
  assert.match(res.headers.get('Content-Type') || '', /text\/event-stream/);
  checkPrivateApiHeaders(res);
  assert.equal(await res.text(), sse);
  assert.equal(f.calls.length, 1);
  assert.equal(f.calls[0].model, TEXT_MODEL);
  assert.ok(Array.isArray(f.calls[0].input.messages) && f.calls[0].input.messages.length >= 1);
});

test('single photo: vision model first, then the text model in JSON mode, read from `response`', async () => {
  const f = fakeEnv((model, input) => {
    if (model === VISION_MODEL) return { response: 'A warm, friendly photo with soft light.' }; // not structured: forces pass 2
    assert.equal(model, TEXT_MODEL);
    if (input.response_format) {
      assert.equal(input.response_format.type, 'json_schema');
      return { response: ANALYSIS };
    }
    return { response: JSON.stringify(ANALYSIS) };
  });
  const res = await worker.fetch(post({ tier: 'magnet', mode: 'quick', imageBase64: PNG_BASE64 }), f.env);
  const body = await res.json();
  assert.equal(res.status, 200, JSON.stringify(body));
  assert.equal(body.overallScore, 7);
  assert.equal(body.verdict, 'KEEP');
  assert.deepEqual(f.calls.map((c) => c.model), [VISION_MODEL, TEXT_MODEL]);
});

test('subscriber photo reuses vision with legacy clients disabled', async () => {
  const f = fakeEnv(() => ({ response: 'Una foto con luz suave.' }));
  Object.assign(f.env, { LEGACY_CLIENTS: '0', REQUIRE_SUBSCRIPTION: '1' });
  const request = (token, payload = { imageBase64: PNG_BASE64, language: 'es' }) =>
    new Request('https://example.workers.dev/photo', {
      method: 'POST',
      headers: token ? { 'X-DateWise-Entitlement': token } : {},
      body: JSON.stringify(payload),
    });
  const unauthenticated = await worker.fetch(request(null), f.env);
  assert.equal(unauthenticated.status, 403);
  assert.equal((await unauthenticated.json()).code, 'SUBSCRIPTION_REQUIRED');
  assert.equal((await worker.fetch(request('invalid'), f.env)).status, 403);
  assert.equal((await worker.fetch(request(JWS, { images: [PNG_BASE64] }), f.env)).status, 400);
  const depleted = fakeEnv(() => assert.fail('AI ran after the budget was exhausted'));
  Object.assign(depleted.env, { LEGACY_CLIENTS: '0', DAILY_NEURON_BUDGET: '1' });
  const stopped = await worker.fetch(request(JWS), depleted.env);
  assert.equal(stopped.status, 503);
  assert.equal((await stopped.json()).code, 'SERVICE_BUDGET_EXHAUSTED');
  const oversized = Buffer.from(PNG_BASE64, 'base64');
  oversized.writeUInt32BE(769, 16);
  assert.equal((await worker.fetch(request(JWS, { imageBase64: oversized.toString('base64') }), f.env)).status, 400);
  assert.equal(f.calls.length, 0);

  const response = await worker.fetch(request(JWS), f.env);
  assert.equal(response.status, 200);
  assert.deepEqual(await response.json(), {
    headline: 'Comentarios sobre tu foto', tips: ['Una foto con luz suave.'],
  });
  assert.deepEqual(f.calls.map(call => call.model), [VISION_MODEL]);
  assert.match(f.calls[0].input.prompt, /headline and tips in Spanish/);

  const failed = fakeEnv(() => { throw new Error("5016: prompt 'agree'"); });
  const budget = String(SUBSCRIBER_PHOTO_NEURONS);
  Object.assign(failed.env, { LEGACY_CLIENTS: '0', DAILY_NEURON_BUDGET: budget, SANDBOX_NEURON_BUDGET: budget });
  assert.equal((await worker.fetch(request(JWS), failed.env)).status, 502);
  assert.equal((await worker.fetch(request(JWS), failed.env)).status, 503);
  assert.equal(failed.calls.length, 1);
});

test('bounded staging chat fails on a license error without calling AI again', async () => {
  const f = fakeEnv(() => { throw new Error("5016: prompt 'agree'"); });
  f.env.BOUNDED_STAGING_QA = '1';
  const body = { coachId: 'ava', messages: [{ role: 'user', content: 'Hello' }] };
  const settled = [];
  const res = await worker.fetch(post(body), f.env, { waitUntil: task => settled.push(task) });
  await Promise.all(settled);
  assert.equal(res.status, 502);
  assert.equal(f.calls.length, 1);
  assert.equal(f.calls[0].input.stream, true);
});

test('bounded staging: a failed provider call gives its whole reservation back to the tester allowance', async () => {
  let fail = true;
  const sse = 'data: {"response":"Hi"}\n\ndata: [DONE]\n\n';
  const f = fakeEnv(() => {
    if (fail) throw new Error('AiError: 3040: Capacity temporarily exceeded');
    return new Response(sse).body;
  });
  const body = { coachId: 'ava', messages: [{ role: 'user', content: 'Hello' }] };
  // Room for exactly one worst-case reservation: if the failed call kept its
  // reservation, the retry would be refused with SERVICE_BUDGET_EXHAUSTED.
  const probe = fakeEnv(() => new Response(sse).body);
  probe.env.BOUNDED_STAGING_QA = '1';
  const logs = [];
  const log = console.log;
  console.log = (line) => logs.push(String(line));
  try {
    const settled = [];
    const ok = await worker.fetch(post(body), probe.env, { waitUntil: (t) => settled.push(t) });
    await ok.text();
    await Promise.all(settled);
  } finally {
    console.log = log;
  }
  const reserve = logs.map((l) => { try { return JSON.parse(l); } catch { return null; } })
    .find((e) => e?.event === 'usage' && e.reserve)?.reserve;
  assert.ok(Number.isSafeInteger(reserve) && reserve > 0, 'reservation logged');
  Object.assign(f.env, {
    BOUNDED_STAGING_QA: '1',
    DAILY_NEURON_BUDGET: String(reserve + Math.floor(reserve / 2)),
    SANDBOX_NEURON_BUDGET: String(reserve + Math.floor(reserve / 2)),
  });
  for (let i = 0; i < 3; i++) {
    const settled = [];
    const failed = await worker.fetch(post(body), f.env, { waitUntil: (t) => settled.push(t) });
    await Promise.all(settled);
    assert.equal(failed.status, 502);
  }
  fail = false;
  const settled = [];
  const res = await worker.fetch(post(body), f.env, { waitUntil: (t) => settled.push(t) });
  assert.equal(res.status, 200, 'the allowance survived three provider failures');
  assert.match(await res.text(), /Hi/);
  await Promise.all(settled);
  assert.equal(f.calls.length, 4);
});

test('single photo: when JSON mode fails, the plain-text fallback on the same text model still parses', async () => {
  const f = fakeEnv((model, input) => {
    if (model === VISION_MODEL) return { response: 'A warm, friendly photo with soft light.' };
    if (input.response_format) throw new Error("JSON Mode couldn't be met");
    return { response: `Here you go: ${JSON.stringify(ANALYSIS)}` };
  });
  const res = await worker.fetch(post({ tier: 'magnet', mode: 'quick', imageBase64: PNG_BASE64 }), f.env);
  const body = await res.json();
  assert.equal(res.status, 200, JSON.stringify(body));
  assert.equal(body.verdict, 'KEEP');
  assert.deepEqual(f.calls.map((c) => c.model), [VISION_MODEL, TEXT_MODEL, TEXT_MODEL]);
});

test('a retired-model error (HTTP 410) surfaces as a 502 with the detail, not a silent empty reply', async () => {
  const f = fakeEnv(() => {
    throw new Error('AiError: 5028: model has been deprecated (410 Gone)');
  });
  const res = await worker.fetch(post({ tier: 'free', messages: [{ role: 'user', content: 'hi' }] }), f.env);
  assert.equal(res.status, 502);
  assert.match((await res.json()).detail, /5028/);
});

test('an oversized request body is refused with 413 before it is parsed or reaches the model (security review M5)', async () => {
  const f = fakeEnv(() => ({ response: 'never' }));
  f.env.LEGACY_CLIENTS = '0'; // as in production (wrangler.toml)
  const big = 'x'.repeat(300 * 1024);
  const res = await worker.fetch(post({ messages: [{ role: 'user', content: big }] }), f.env);
  assert.equal(res.status, 413);
  assert.equal((await res.json()).code, 'PAYLOAD_TOO_LARGE');
  assert.equal(f.calls.length, 0);
  const declared = new Request('https://example.workers.dev/', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'Content-Length': String(10 * 1024 * 1024), 'X-DateWise-Entitlement': JWS },
    body: '{}',
  });
  assert.equal((await worker.fetch(declared, f.env)).status, 413);
});

test('an oversized v1-signature request (no token) gets the 426 update notice, not a bare 413, once v1 is not served (code review M1)', async () => {
  const f = fakeEnv(() => ({ response: 'never' }));
  f.env.LEGACY_CLIENTS = '0'; // as in production (wrangler.toml)
  // A v1 (1.0.2) photo request: base64 image, no X-DateWise-Entitlement header, well over the 256 KB cap.
  const v1Photo = (headers = {}) =>
    new Request('https://example.workers.dev/', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', Origin: 'https://datewiseai.com', ...headers },
      body: JSON.stringify({ tier: 'magnet', imageBase64: 'A'.repeat(600 * 1024) }),
    });
  for (const headers of [{}, { 'Content-Length': String(10 * 1024 * 1024) }]) {
    const res = await worker.fetch(v1Photo(headers), f.env);
    assert.equal(res.status, 426);
    const out = await res.json();
    assert.equal(out.code, 'APP_UPDATE_REQUIRED');
    assert.match(out.message, /update DateWise from the App Store/);
  }
  // A small v1 photo request already got the same notice.
  const small = new Request('https://example.workers.dev/', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ tier: 'magnet', imageBase64: 'A'.repeat(1000) }),
  });
  assert.equal((await worker.fetch(small, f.env)).status, 426);
  assert.equal(f.calls.length, 0);
  // While v1 is still served (LEGACY_CLIENTS=1), an over-cap body is a plain 413.
  f.env.LEGACY_CLIENTS = '1';
  const huge = new Request('https://example.workers.dev/', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ tier: 'magnet', imageBase64: 'A'.repeat(9 * 1024 * 1024) }),
  });
  assert.equal((await worker.fetch(huge, f.env)).status, 413);
});


// --- chat-v8 token economy ---------------------------------------------------
const okStream = () => new Response('data: {"response":"Hi"}\n\ndata: [DONE]\n\n').body;
const send = async (env, body) => {
  const settled = [];
  const res = await worker.fetch(post(body), env, { waitUntil: (t) => settled.push(t) });
  const text = await res.text();
  await Promise.all(settled);
  return { res, text };
};

test('a repeated turn id is served and charged once; a failed first attempt frees it for the retry', async () => {
  let fail = false;
  const f = fakeEnv(() => { if (fail) throw new Error('AiError: 3040: Capacity temporarily exceeded'); return okStream(); });
  const body = { coachId: 'ava', turnId: 'turn-000001', messages: [{ role: 'user', content: 'Hello' }] };
  assert.equal((await send(f.env, body)).res.status, 200);
  const dup = await send(f.env, body);
  assert.equal(dup.res.status, 409);
  assert.equal(JSON.parse(dup.text).code, 'DUPLICATE_REQUEST');
  assert.equal(f.calls.length, 1, 'the duplicate never reached the model');
  // A different turn, or the same turn id with new text, is a new request.
  assert.equal((await send(f.env, { ...body, turnId: 'turn-000002' })).res.status, 200);
  assert.equal((await send(f.env, { ...body, messages: [{ role: 'user', content: 'Hello again' }] })).res.status, 200);
  // No turn id (older apps): no dedupe, exactly as before.
  const plain = { coachId: 'ava', messages: [{ role: 'user', content: 'Hi' }] };
  assert.equal((await send(f.env, plain)).res.status, 200);
  assert.equal((await send(f.env, plain)).res.status, 200);
  // The app's single retry after a 502 is served (the failure cost nothing).
  fail = true;
  const retryBody = { ...body, turnId: 'turn-000003' };
  assert.equal((await send(f.env, retryBody)).res.status, 502);
  fail = false;
  assert.equal((await send(f.env, retryBody)).res.status, 200);
  // Malformed turn ids are ignored, not trusted.
  assert.equal((await send(f.env, { ...plain, turnId: 'x' })).res.status, 200);
  assert.equal((await send(f.env, { ...plain, turnId: 'x' })).res.status, 200);
  // Only salted hashes are kept, never the text.
  const states = [...f.env.USAGE_GUARD.objects.values()].map((o) => JSON.stringify(o.data.get('u') || {}));
  assert.ok(states.some((s) => /"dd":\{"[0-9a-f]{32}"/.test(s)));
  for (const s of states) assert.ok(!s.includes('turn-00000') && !s.includes('Hello'));
});

test('a turn whose first attempt was cancelled is served on retry; while it still runs the retry is told to come back soon', async () => {
  // A stream that never finishes: the first attempt is "running" until its client goes away.
  const hanging = () => new ReadableStream({
    start(c) { c.enqueue(new TextEncoder().encode('data: {"response":"Hi"}\n\n')); },
  });
  let stream = hanging;
  const f = fakeEnv(() => stream());
  const body = { coachId: 'ava', turnId: 'turn-cancel01', messages: [{ role: 'user', content: 'Hello there' }] };
  const settled = [];
  const first = await worker.fetch(post(body), f.env, { waitUntil: (t) => settled.push(t) });
  assert.equal(first.status, 200);
  const reader = first.body.getReader();
  await reader.read();
  // A retry while the first attempt is still held: refused (never answered or charged twice), told to come back in seconds.
  const early = await send(f.env, body);
  assert.equal(early.res.status, 409);
  assert.equal(JSON.parse(early.text).code, 'DUPLICATE_REQUEST');
  assert.ok(Number(early.res.headers.get('Retry-After')) <= 3, 'a running first attempt frees its turn soon');
  assert.equal(f.calls.length, 1, 'the early retry never reached the model');
  // The client goes away (connection dropped / Stop): the turn is freed, and the retry is served.
  await reader.cancel();
  await Promise.all(settled);
  stream = okStream;
  const retry = await send(f.env, body);
  assert.equal(retry.res.status, 200);
  assert.match(retry.text, /Hi/);
  assert.equal(f.calls.length, 2);
  // Once answered, the turn stays claimed: a third copy is not served.
  assert.equal((await send(f.env, body)).res.status, 409);
});

test('long conversations send the newest turns plus a short summary, never the whole history', async () => {
  const f = fakeEnv(okStream);
  const messages = [];
  for (let i = 0; i < 20; i++) {
    messages.push({ role: 'user', content: `user message ${i} ${'x'.repeat(300)}` });
    messages.push({ role: 'assistant', content: `coach reply ${i} ${'y'.repeat(300)}` });
  }
  messages.push({ role: 'user', content: 'latest question' });
  assert.equal((await send(f.env, { coachId: 'ava', messages })).res.status, 200);
  const sent = f.calls[0].input.messages;
  assert.equal(sent[0].role, 'system');
  assert.equal(sent[1].role, 'user');
  assert.match(sent[1].content, /^\(Summary of what I said earlier in this chat, oldest first:\)/);
  assert.ok(sent[1].content.length < 700);
  assert.ok(!sent[1].content.includes('coach reply'), 'older coach replies are left out');
  assert.equal(sent.length, 2 + 6);
  assert.equal(sent.at(-1).content, 'latest question');
  assert.ok(!sent.some((m) => m.role === 'system' && m !== sent[0]), 'the summary is never system text');
});

test('CHAT_MODEL selects an allowed chat model; anything else keeps Llama 3.3 70B', async () => {
  for (const [value, expected] of [
    ['@cf/google/gemma-4-26b-a4b-it', '@cf/google/gemma-4-26b-a4b-it'],
    [undefined, TEXT_MODEL],
    ['@cf/qwen/qwen3.8-27b', TEXT_MODEL],
    ['@cf/meta/llama-3.1-8b-instruct-fp8', TEXT_MODEL],
  ]) {
    const f = fakeEnv(okStream);
    if (value) f.env.CHAT_MODEL = value;
    assert.equal((await send(f.env, { coachId: 'sofia', messages: [{ role: 'user', content: 'Hola' }] })).res.status, 200);
    assert.equal(f.calls[0].model, expected, String(value));
  }
});
