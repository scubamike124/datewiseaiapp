import { spawn } from 'node:child_process';
import { randomBytes } from 'node:crypto';
import { accessSync, constants } from 'node:fs';
import http from 'node:http';
import { createInterface } from 'node:readline';
import { DatabaseSync } from 'node:sqlite';
import { fileURLToPath } from 'node:url';

import { checkEntitlement, guardConfig } from '../cost_guard.js';
import { handleSpeech } from '../kokoro_speech.mjs';

const { KOKORO_MODEL, KOKORO_VOICES, KOKORO_USAGE_DB } = process.env;
if (!KOKORO_MODEL || !KOKORO_VOICES || !KOKORO_USAGE_DB || KOKORO_USAGE_DB === ':memory:') {
  throw new Error('Kokoro requires model and voice files and a persistent usage database');
}
const budget = Number(process.env.KOKORO_DAILY_CHARACTERS ?? 0);
if (!Number.isSafeInteger(budget) || budget < 0 || budget > 100_000) {
  throw new Error('Invalid daily speech budget');
}
const trialBudget = Number(process.env.KOKORO_TRIAL_CHARACTERS ?? 3_000);
if (!Number.isSafeInteger(trialBudget) || trialBudget < 1 || trialBudget > 100_000) {
  throw new Error('Invalid trial speech budget');
}

const ledger = new DatabaseSync(KOKORO_USAGE_DB);
ledger.exec(`CREATE TABLE IF NOT EXISTS speech_usage (
  day TEXT PRIMARY KEY, characters INTEGER NOT NULL, requests INTEGER NOT NULL
)`);
const reserve = ledger.prepare(`
  INSERT INTO speech_usage
  SELECT :day, :units, 1
  WHERE :units <= :daily AND :units + (SELECT COALESCE(SUM(characters), 0) FROM speech_usage) <= :trial
  ON CONFLICT(day) DO UPDATE SET
    characters = characters + excluded.characters, requests = requests + 1
  WHERE characters + excluded.characters <= :daily
  RETURNING characters, requests
`);
// A render dropped before it started (its client left while it waited) gives its characters back.
const refund = ledger.prepare(`
  UPDATE speech_usage SET characters = MAX(0, characters - :units), requests = MAX(0, requests - 1) WHERE day = :day
`);
const spent = ledger.prepare(`
  SELECT COALESCE(SUM(characters), 0) AS total, COALESCE(SUM(CASE WHEN day = :day THEN characters END), 0) AS today
  FROM speech_usage
`);

const python = process.env.KOKORO_PYTHON ?? 'python3';
function setting(name, fallback, min, max) {
  const value = Number(process.env[name] ?? fallback);
  if (!Number.isSafeInteger(value) || value < min || value > max) throw new Error(`Invalid ${name}`);
  return value;
}
// Build 55319 unloaded the engine after 45 s, so most conversation turns paid a cold start (Python, ONNX Runtime and
// the model) inside a four-second deadline, which then killed the engine and made the next turn cold again. The engine
// now stays loaded while the service is awake (Railway still sleeps the whole service when it is idle), startup has its
// own deadline, and the render deadline grows with the text instead of a flat four seconds (a 150-character sentence,
// the longest chunk the app sends, took 4.2 s on a 4-core machine).
const idleMs = setting('KOKORO_ENGINE_IDLE_MS', 300_000, 1_000, 900_000);
const startupMs = setting('KOKORO_STARTUP_TIMEOUT_MS', 20_000, 100, 60_000);
const renderBaseMs = setting('KOKORO_RENDER_BASE_MS', 3_000, 100, 20_000);
const renderPerCharMs = setting('KOKORO_RENDER_MS_PER_CHAR', 40, 0, 200);
// One render runs; up to this many more wait (the app asks for the next sentence while the current one plays).
const maxQueued = setting('KOKORO_MAX_QUEUED', 2, 0, 8);
// Warm-up calls for the whole service per minute (the app sends at most one a minute per user).
const warmPerMinute = setting('KOKORO_WARM_PER_MINUTE', 30, 1, 600);
const renderDeadlineMs = chars => Math.min(20_000, renderBaseMs + renderPerCharMs * chars);
for (const path of [KOKORO_MODEL, KOKORO_VOICES]) accessSync(path, constants.R_OK);

let engine;
let idleTimer;
let queued = 0;
const waiting = [];
let running = false;

function stopEngine() {
  engine?.fail(new Error('renderer stopped'));
}

/** Starts the warm engine once; later calls return the same one. `ready` settles when the model is loaded. */
function startEngine() {
  if (engine) return engine;
  const child = spawn(python, [
    fileURLToPath(new URL('./render.py', import.meta.url)), KOKORO_MODEL, KOKORO_VOICES,
  ], { stdio: ['pipe', 'pipe', 'ignore'] });
  let markReady;
  let markFailed;
  const current = {
    child,
    isReady: false,
    pending: undefined,
    ready: new Promise((resolve, reject) => { markReady = resolve; markFailed = reject; }),
    fail(error) {
      if (engine === current) engine = undefined;
      clearTimeout(startTimer);
      child.kill('SIGKILL');
      markFailed(error);
      current.pending?.reject(error);
      current.pending = undefined;
    },
  };
  current.ready.catch(() => {});
  const startTimer = setTimeout(() => current.fail(new Error('renderer start timed out')), startupMs);
  startTimer.unref();
  const stopped = () => current.fail(new Error('renderer stopped'));
  child.on('error', stopped);
  child.stdin.on('error', stopped);
  child.on('exit', stopped);
  createInterface({ input: child.stdout }).on('line', line => {
    if (engine !== current) return;
    let reply;
    try {
      reply = JSON.parse(line);
    } catch {
      current.fail(new Error('renderer sent invalid data'));
      return;
    }
    if (reply.ready === true) {
      clearTimeout(startTimer);
      current.isReady = true;
      markReady();
      return;
    }
    const pending = current.pending;
    current.pending = undefined;
    if (!pending) return;
    if (reply.error) pending.reject(new Error('renderer failed'));
    else pending.resolve(reply);
  });
  engine = current;
  return current;
}

function scheduleIdle() {
  clearTimeout(idleTimer);
  if (queued === 0) idleTimer = setTimeout(stopEngine, idleMs).unref();
}

async function renderOnEngine(request) {
  const current = startEngine();
  await current.ready;
  if (engine !== current) throw new Error('renderer stopped');
  return await new Promise((resolve, reject) => {
    const timer = setTimeout(() => current.fail(new Error('renderer timed out')), renderDeadlineMs(request.text.length));
    current.pending = {
      resolve: value => { clearTimeout(timer); resolve(value); },
      reject: error => { clearTimeout(timer); reject(error); },
    };
    current.child.stdin.write(JSON.stringify(request) + '\n');
  });
}

class RenderAborted extends Error {}

/**
 * Runs renders one at a time, in arrival order (each caller holds a slot from [admitRender]). A render whose [signal]
 * aborts (its client left) while it waits is dropped at once with [RenderAborted]; one already running finishes.
 */
function render(request, signal) {
  clearTimeout(idleTimer);
  return new Promise((resolve, reject) => {
    const job = { request, resolve, reject };
    if (signal?.aborted) {
      reject(new RenderAborted());
      return;
    }
    waiting.push(job);
    signal?.addEventListener('abort', () => {
      const i = waiting.indexOf(job);
      if (i < 0) return;
      waiting.splice(i, 1);
      reject(new RenderAborted());
    }, { once: true });
    pump();
  });
}

async function pump() {
  if (running) return;
  const job = waiting.shift();
  if (!job) return;
  running = true;
  try {
    job.resolve(await renderOnEngine(job.request));
  } catch (error) {
    job.reject(error);
  } finally {
    running = false;
    pump();
  }
}

let warmWindow = 0;
let warmCalls = 0;
/** The global warm-up throttle: false once [warmPerMinute] calls were made in the current minute. */
function admitWarm(now = Date.now()) {
  if (now - warmWindow >= 60_000) {
    warmWindow = now;
    warmCalls = 0;
  }
  if (warmCalls >= warmPerMinute) return false;
  warmCalls++;
  return true;
}

/** Takes a render slot (one running plus [maxQueued] waiting), or returns false when none is free. */
function admitRender() {
  if (queued > maxQueued) return false;
  queued++;
  clearTimeout(idleTimer);
  return true;
}

function releaseRender() {
  queued--;
  scheduleIdle();
}

const clips = new Map();
function prune() {
  for (const [id, clip] of clips) if (clip.expiresAt <= Date.now()) clips.delete(id);
  while (clips.size >= 16) clips.delete(clips.keys().next().value);
}
const entitlementConfig = guardConfig({ ALLOW_SANDBOX: '1', EXPIRY_LEEWAY_MINUTES: '0' });
const maxBody = 8_192;

function send(res, status, body) {
  res.writeHead(status, { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' });
  res.end(JSON.stringify(body));
}
function serveClip(req, res, clip) {
  const audio = clip.audio;
  const headers = { 'Content-Type': 'audio/wav', 'Accept-Ranges': 'bytes', 'Cache-Control': 'no-store' };
  const range = req.headers.range;
  let start = 0;
  let end = audio.length - 1;
  if (range) {
    const match = /^bytes=(\d*)-(\d*)$/.exec(range);
    if (match?.[1]) {
      start = Number(match[1]);
      if (match[2]) end = Math.min(end, Number(match[2]));
    } else if (match?.[2]) {
      start = Math.max(0, audio.length - Number(match[2]));
    } else {
      start = audio.length;
    }
    if (start > end) {
      res.writeHead(416, { ...headers, 'Content-Range': `bytes */${audio.length}` }).end();
      return;
    }
    headers['Content-Range'] = `bytes ${start}-${end}/${audio.length}`;
  }
  res.writeHead(range ? 206 : 200, { ...headers, 'Content-Length': end - start + 1 });
  res.end(req.method === 'HEAD' ? undefined : audio.subarray(start, end + 1));
}

const server = http.createServer(async (req, res) => {
  try {
    if (req.url === '/health' && req.method === 'GET') {
      send(res, budget > 0 ? 200 : 503, { ready: budget > 0 });
      return;
    }
    const clip = clips.get(req.url);
    if (clip && clip.expiresAt > Date.now() && ['GET', 'HEAD'].includes(req.method)) {
      serveClip(req, res, clip);
      return;
    }
    const warm = req.url === '/v1/warm' && req.method === 'POST';
    if (!warm && (req.url !== '/v1/speech' || req.method !== 'POST')) {
      send(res, 404, { error: 'not_found' });
      return;
    }
    if (budget === 0 || (!warm && queued > maxQueued)) {
      send(res, 503, { error: 'speech_unavailable' });
      return;
    }
    if (warm && !admitWarm()) {
      send(res, 429, { error: 'warm_limit' });
      return;
    }
    const entitlement = req.headers['x-datewise-entitlement'];
    const localToken = process.env.KOKORO_LOCAL_TEST_TOKEN;
    // The synthetic credential is never accepted on a network bind.
    const localTest = bind === '127.0.0.1' && localToken?.length >= 32 && entitlement === localToken;
    if (!localTest) {
      const proof = typeof entitlement === 'string' && await checkEntitlement(entitlement, entitlementConfig, Date.now());
      if (proof?.tx?.environment !== 'Sandbox' || proof.code) {
        send(res, 403, { error: 'sandbox_subscription_required' });
        return;
      }
    }
    if (warm) {
      // Loads the model ahead of the first sentence (the app calls this when the user starts talking), so the
      // reply does not wait for a cold start. Nothing is rendered or charged; only subscribers can call it.
      const usage = spent.get({ day: new Date().toISOString().slice(0, 10) });
      if (usage.today >= budget || usage.total >= trialBudget) {
        // Nothing could be rendered: do not load the model for it.
        send(res, 429, { error: 'speech_limit' });
        return;
      }
      // An engine that is already loaded keeps its own idle timer: warm-ups alone never keep it loaded.
      const fresh = !engine;
      const current = startEngine();
      if (fresh) scheduleIdle();
      send(res, current.isReady ? 200 : 202, { ready: current.isReady });
      return;
    }
    const chunks = [];
    let size = 0;
    for await (const chunk of req) {
      size += chunk.length;
      if (size > maxBody) {
        send(res, 413, { error: 'request_too_large' });
        return;
      }
      chunks.push(chunk);
    }
    if (!admitRender()) {
      send(res, 503, { error: 'speech_unavailable' });
      return;
    }
    let budgetExceeded = false;
    // The client hung up before its answer: a render still waiting in the queue is dropped and refunded.
    const left = new AbortController();
    res.on('close', () => {
      if (!res.writableEnded) left.abort();
    });
    try {
      const result = await handleSpeech({
        method: req.method,
        contentType: req.headers['content-type'],
        rawBody: Buffer.concat(chunks).toString('utf8'),
      }, { render: async request => {
        const day = new Date().toISOString().slice(0, 10);
        const units = request.text.length;
        const usage = reserve.get({ day, units, daily: budget, trial: trialBudget });
        if (!usage) {
          budgetExceeded = true;
          throw new Error('daily limit');
        }
        const start = performance.now();
        let dropped = false;
        try {
          let rendered;
          try {
            rendered = await render(request, left.signal);
          } catch (error) {
            if (error instanceof RenderAborted) {
              dropped = true;
              refund.run({ day, units });
            }
            throw error;
          }
          const { audio, timeline } = rendered;
          const audioUrl = '/clips/' + randomBytes(24).toString('hex') + '.wav';
          prune();
          const ttl = 60_000;
          clips.set(audioUrl, { audio: Buffer.from(audio, 'base64'), expiresAt: Date.now() + ttl });
          setTimeout(() => clips.delete(audioUrl), ttl).unref();
          return { timeline, audio_url: audioUrl };
        } finally {
          console.log(JSON.stringify(dropped
            ? { event: 'speech_refund', day, units }
            : { event: 'speech_usage', day, ...usage, render_ms: Math.round(performance.now() - start) }));
        }
      } });
      if (!res.destroyed) {
        send(res, budgetExceeded ? 429 : result.status, budgetExceeded ? { error: 'speech_limit' } : result.json);
      }
    } finally {
      releaseRender();
    }
  } catch {
    if (!res.headersSent) send(res, 503, { error: 'speech_unavailable' });
  }
});
const bind = process.env.KOKORO_BIND ?? '127.0.0.1';
server.requestTimeout = 10_000;
server.headersTimeout = 5_000;
server.listen(Number(process.env.PORT ?? 8788), bind);
