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

const python = process.env.KOKORO_PYTHON ?? 'python3';
const idleMs = Number(process.env.KOKORO_ENGINE_IDLE_MS ?? 45_000);
if (!Number.isSafeInteger(idleMs) || idleMs < 1_000 || idleMs > 300_000) {
  throw new Error('Invalid renderer idle timeout');
}
for (const path of [KOKORO_MODEL, KOKORO_VOICES]) accessSync(path, constants.R_OK);

let engine;
let idleTimer;
let pending;
function stopEngine() {
  const child = engine;
  engine = undefined;
  child?.kill('SIGKILL');
}

function startEngine(request) {
  const child = spawn(python, [
    fileURLToPath(new URL('./render.py', import.meta.url)), KOKORO_MODEL, KOKORO_VOICES,
  ], { stdio: ['pipe', 'pipe', 'ignore'] });
  engine = child;
  const stopped = () => {
    if (engine !== child) return;
    stopEngine();
    pending?.reject(new Error('renderer stopped'));
  };
  child.on('error', stopped);
  child.stdin.on('error', stopped);
  child.on('exit', stopped);

  createInterface({ input: child.stdout }).on('line', line => {
    if (engine !== child || !pending) return;
    try {
      const reply = JSON.parse(line);
      if (reply.ready === true) child.stdin.write(JSON.stringify(request) + '\n');
      else if (reply.error) pending.reject(new Error('renderer failed'));
      else pending.resolve(reply);
    } catch {
      pending.reject(new Error('renderer sent invalid data'));
    }
  });
}

async function render(request) {
  clearTimeout(idleTimer);
  let timer;
  try {
    return await new Promise((resolve, reject) => {
      pending = { resolve, reject };
      timer = setTimeout(() => {
        stopEngine();
        reject(new Error('renderer timed out'));
      }, 4_000);
      if (engine) engine.stdin.write(JSON.stringify(request) + '\n');
      else startEngine(request);
    });
  } finally {
    pending = undefined;
    clearTimeout(timer);
    idleTimer = setTimeout(stopEngine, idleMs).unref();
  }
}

const clips = new Map();
function prune() {
  for (const [id, clip] of clips) if (clip.expiresAt <= Date.now()) clips.delete(id);
  while (clips.size >= 16) clips.delete(clips.keys().next().value);
}
const entitlementConfig = guardConfig({ ALLOW_SANDBOX: '1', EXPIRY_LEEWAY_MINUTES: '0' });
const maxBody = 8_192;
let rendering = false;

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
    if (req.url !== '/v1/speech' || req.method !== 'POST') {
      send(res, 404, { error: 'not_found' });
      return;
    }
    if (budget === 0 || rendering) {
      send(res, 503, { error: 'speech_unavailable' });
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
    if (rendering) {
      send(res, 503, { error: 'speech_unavailable' });
      return;
    }
    rendering = true;
    let budgetExceeded = false;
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
        try {
          const { audio, timeline } = await render(request);
          const audioUrl = '/clips/' + randomBytes(24).toString('hex') + '.wav';
          prune();
          const ttl = 60_000;
          clips.set(audioUrl, { audio: Buffer.from(audio, 'base64'), expiresAt: Date.now() + ttl });
          setTimeout(() => clips.delete(audioUrl), ttl).unref();
          return { timeline, audio_url: audioUrl };
        } finally {
          console.log(JSON.stringify({ event: 'speech_usage', day, ...usage, render_ms: Math.round(performance.now() - start) }));
        }
      } });
      send(res, budgetExceeded ? 429 : result.status, budgetExceeded ? { error: 'speech_limit' } : result.json);
    } finally {
      rendering = false;
    }
  } catch {
    if (!res.headersSent) send(res, 503, { error: 'speech_unavailable' });
  }
});
const bind = process.env.KOKORO_BIND ?? '127.0.0.1';
server.requestTimeout = 10_000;
server.headersTimeout = 5_000;
server.listen(Number(process.env.PORT ?? 8788), bind);
