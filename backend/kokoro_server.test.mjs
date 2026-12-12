// The standalone Kokoro renderer (backend/kokoro/server.mjs) with a fake engine in place of Python and the model, so the
// startup, deadline, queue and warm-up behavior that set the voice latency is tested without a model or the network.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { chmodSync, mkdtempSync, readFileSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';

const serverPath = fileURLToPath(new URL('./kokoro/server.mjs', import.meta.url));
const token = 'local-synthetic-token-for-tests-0123456789';
const sentence = { text: 'That is a good first message.', voice: 'af_bella', lang: 'en-us', speed: 0.86 };

// The fake engine: "ready" after FAKE_STARTUP_MS, then one reply per request line after FAKE_RENDER_MS. Each start is
// counted in a file, so a test can see whether a request paid a cold start.
const FAKE_ENGINE = `
import { appendFileSync } from 'node:fs';
import { createInterface } from 'node:readline';
appendFileSync(process.env.FAKE_STARTS, 'start\\n');
const wav = Buffer.alloc(48).toString('base64');
setTimeout(() => {
  console.log(JSON.stringify({ ready: true }));
  const queue = [];
  let busy = false;
  const next = () => {
    if (busy || queue.length === 0) return;
    busy = true;
    const line = queue.shift();
    setTimeout(() => {
      const request = JSON.parse(line);
      console.log(JSON.stringify({ audio: wav, timeline: { fps: 25, sentences: [{ text: request.text, start_s: 0, duration_s: 1, mouth: [0.2] }] } }));
      busy = false;
      next();
    }, Number(process.env.FAKE_RENDER_MS));
  };
  createInterface({ input: process.stdin }).on('line', line => { queue.push(line); next(); });
}, Number(process.env.FAKE_STARTUP_MS));
`;

async function startServer(env) {
  const dir = mkdtempSync(join(tmpdir(), 'kokoro-server-'));
  writeFileSync(join(dir, 'model.onnx'), 'model');
  writeFileSync(join(dir, 'voices.bin'), 'voices');
  writeFileSync(join(dir, 'engine.mjs'), FAKE_ENGINE);
  const starts = join(dir, 'starts.txt');
  writeFileSync(starts, '');
  const launcher = join(dir, 'engine.sh');
  writeFileSync(launcher, `#!/bin/sh\nexec "${process.execPath}" "${join(dir, 'engine.mjs')}"\n`);
  chmodSync(launcher, 0o755);
  const port = 20_000 + Math.floor(Math.random() * 20_000);
  const child = spawn(process.execPath, ['--no-warnings', serverPath], {
    env: {
      PATH: process.env.PATH,
      PORT: String(port),
      KOKORO_MODEL: join(dir, 'model.onnx'),
      KOKORO_VOICES: join(dir, 'voices.bin'),
      KOKORO_USAGE_DB: join(dir, 'usage.sqlite'),
      KOKORO_PYTHON: launcher,
      KOKORO_DAILY_CHARACTERS: '5000',
      KOKORO_TRIAL_CHARACTERS: '5000',
      KOKORO_LOCAL_TEST_TOKEN: token,
      FAKE_STARTS: starts,
      FAKE_STARTUP_MS: '50',
      FAKE_RENDER_MS: '50',
      ...env,
    },
    stdio: ['ignore', 'ignore', 'pipe'],
  });
  const base = `http://127.0.0.1:${port}`;
  for (let i = 0; i < 100; i++) {
    try {
      if ((await fetch(base + '/health')).ok) break;
    } catch {
      await new Promise(r => setTimeout(r, 50));
    }
  }
  return {
    base,
    starts: () => readFileSync(starts, 'utf8').split('\n').filter(Boolean).length,
    stop: () => child.kill('SIGKILL'),
  };
}

async function speak(base, body = sentence, auth = token, signal) {
  const clock = performance.now();
  const response = await fetch(base + '/v1/speech', {
    signal,
    method: 'POST',
    headers: { 'content-type': 'application/json', ...(auth ? { 'x-datewise-entitlement': auth } : {}) },
    body: JSON.stringify(body),
  });
  return { status: response.status, json: await response.json(), ms: performance.now() - clock };
}

const warm = (base, auth = token) => fetch(base + '/v1/warm', {
  method: 'POST',
  headers: auth ? { 'x-datewise-entitlement': auth } : {},
});

test('a cold start slower than the render deadline still renders (build 55319 timed out and killed the engine)', async () => {
  // Default deadlines. Startup 2.8 s plus a 1.5 s render: in build 55319 one four-second deadline covered both, so a
  // cold engine on a slower host was killed and every later turn started cold again.
  const server = await startServer({ FAKE_STARTUP_MS: '2800', FAKE_RENDER_MS: '1500' });
  try {
    const first = await speak(server.base);
    assert.equal(first.status, 200, JSON.stringify(first.json));
    assert.match(first.json.audio_url, /^\/clips\/[0-9a-f]{48}\.wav$/);
    const second = await speak(server.base);
    assert.equal(second.status, 200);
    assert.equal(server.starts(), 1, 'the engine stays loaded between requests');
  } finally {
    server.stop();
  }
});

test('the render deadline grows with the text, so the longest sentence chunk is not cut off', async () => {
  // Default deadlines. A 150-character sentence (SpeechText.longSentence) took 4.2 s on a 4-core machine; build 55319
  // allowed 4 s for any text. Now: 3 s + 40 ms per character = 9 s.
  const server = await startServer({ FAKE_RENDER_MS: '4300' });
  try {
    const long = await speak(server.base, { ...sentence, text: 'a'.repeat(149) + '.' });
    assert.equal(long.status, 200);
  } finally {
    server.stop();
  }
});

test('the next sentence can be requested while one renders (build 55319 answered 503)', async () => {
  const server = await startServer({ FAKE_RENDER_MS: '200' });
  try {
    const [a, b, c] = await Promise.all([speak(server.base), speak(server.base), speak(server.base)]);
    assert.deepEqual([a.status, b.status, c.status], [200, 200, 200]);
    // Rendered one at a time, in order.
    assert.ok(b.ms >= a.ms && c.ms >= b.ms);
  } finally {
    server.stop();
  }
});

test('the render queue stays bounded', async () => {
  const server = await startServer({ FAKE_RENDER_MS: '300', KOKORO_MAX_QUEUED: '1' });
  try {
    const results = await Promise.all([speak(server.base), speak(server.base), speak(server.base)]);
    assert.deepEqual(results.map(r => r.status).sort(), [200, 200, 503]);
  } finally {
    server.stop();
  }
});

test('warm-up loads the engine ahead of the reply, needs a subscriber and charges nothing', async () => {
  const server = await startServer({ FAKE_STARTUP_MS: '1500', FAKE_RENDER_MS: '100', KOKORO_DAILY_CHARACTERS: '40' });
  try {
    assert.equal((await warm(server.base, null)).status, 403);
    assert.equal((await warm(server.base, 'not-a-token')).status, 403);
    assert.equal(server.starts(), 0, 'no engine for an unauthenticated warm-up');
    const response = await warm(server.base);
    assert.equal(response.status, 202);
    assert.deepEqual(await response.json(), { ready: false });
    // The user is still talking and the coach is still thinking while the model loads.
    await new Promise(r => setTimeout(r, 1700));
    assert.deepEqual(await (await warm(server.base)).json(), { ready: true });
    const reply = await speak(server.base);
    assert.equal(reply.status, 200);
    assert.ok(reply.ms < 1000, `first sentence after warm-up took ${Math.round(reply.ms)} ms`);
    assert.equal(server.starts(), 1);
    // The 29-character render is the only charge: a second one fits the 40-character day only if warm-ups cost nothing.
    assert.equal((await speak(server.base, { ...sentence, text: 'Hi.' })).status, 200);
  } finally {
    server.stop();
  }
});

test('unauthenticated speech is refused without starting the engine', async () => {
  const server = await startServer({});
  try {
    assert.equal((await speak(server.base, sentence, null)).status, 403);
    assert.equal(server.starts(), 0);
  } finally {
    server.stop();
  }
});

test('an idle engine is unloaded after the configured time and restarts on demand', async () => {
  const server = await startServer({ KOKORO_ENGINE_IDLE_MS: '1000' });
  try {
    assert.equal((await speak(server.base)).status, 200);
    await new Promise(r => setTimeout(r, 1300));
    assert.equal((await speak(server.base)).status, 200);
    assert.equal(server.starts(), 2);
  } finally {
    server.stop();
  }
});

test('by default the engine stays loaded for five minutes, not the 45 seconds of build 55319', () => {
  const source = readFileSync(serverPath, 'utf8');
  assert.match(source, /setting\('KOKORO_ENGINE_IDLE_MS', 300_000,/);
  assert.match(source, /setting\('KOKORO_STARTUP_TIMEOUT_MS', 20_000,/);
});

test('warm-up is throttled for the whole service', async () => {
  const server = await startServer({ KOKORO_WARM_PER_MINUTE: '2' });
  try {
    assert.equal((await warm(server.base)).status, 202);
    assert.ok([200, 202].includes((await warm(server.base)).status));
    assert.equal((await warm(server.base)).status, 429);
    assert.equal((await warm(server.base, null)).status, 429, 'refused before any entitlement work');
  } finally {
    server.stop();
  }
});

test('warm-up is refused once the speech budget is spent, without loading the model', async () => {
  const spentServer = await startServer({ KOKORO_DAILY_CHARACTERS: '3' });
  try {
    assert.equal((await speak(spentServer.base, { ...sentence, text: 'Hey' })).status, 200);
    const startsBefore = spentServer.starts();
    const response = await warm(spentServer.base);
    assert.equal(response.status, 429);
    assert.deepEqual(await response.json(), { error: 'speech_limit' });
    assert.equal(spentServer.starts(), startsBefore);
  } finally {
    spentServer.stop();
  }
});

test('warm-up does not keep an already loaded engine loaded', async () => {
  const server = await startServer({ KOKORO_ENGINE_IDLE_MS: '1000' });
  try {
    assert.equal((await speak(server.base)).status, 200);
    await new Promise(r => setTimeout(r, 600));
    assert.equal((await warm(server.base)).status, 200);
    await new Promise(r => setTimeout(r, 700));
    // Unloaded 1 s after the render, not 1 s after the warm-up.
    assert.equal((await speak(server.base)).status, 200);
    assert.equal(server.starts(), 2);
  } finally {
    server.stop();
  }
});

test('a queued render whose client left is dropped and refunded, freeing its slot', async () => {
  // Two slots (one running, one waiting) and a budget for exactly two 10-character renders.
  const server = await startServer({ FAKE_RENDER_MS: '500', KOKORO_MAX_QUEUED: '1', KOKORO_DAILY_CHARACTERS: '20' });
  const ten = { ...sentence, text: 'Ten chars.' };
  try {
    const first = speak(server.base, ten);
    await new Promise(r => setTimeout(r, 100));
    const leaving = new AbortController();
    const abandoned = speak(server.base, ten, token, leaving.signal).catch(error => error);
    await new Promise(r => setTimeout(r, 100));
    leaving.abort();
    assert.equal((await abandoned).name, 'AbortError');
    await new Promise(r => setTimeout(r, 50));
    // Without the drop this is 503 (no free slot) and then 429 (the abandoned render was charged).
    const next = await speak(server.base, ten);
    assert.equal(next.status, 200, JSON.stringify(next.json));
    assert.equal((await first).status, 200);
  } finally {
    server.stop();
  }
});
