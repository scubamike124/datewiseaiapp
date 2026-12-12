// Runs only synthetic conversations against the isolated staging Worker.
import { macVoicePlayers } from './native_playback.mjs';

const origin = process.env.DW_STAGING_ORIGIN || '';
const credential = process.env.DW_STAGING_PROBE_TOKEN || '';
const verifiedHeadroom = Number(process.env.DW_VERIFIED_SHARED_HEADROOM);
const verifiedDate = process.env.DW_VERIFIED_SHARED_UTC_DAY;
const model = '@cf/meta/llama-3.3-70b-instruct-fp8-fast';

async function request(path) {
  return fetch(origin + path, {
    method: 'POST',
    headers: { 'X-DateWise-Staging-Probe': credential },
    redirect: 'error',
    signal: AbortSignal.timeout(45000),
  });
}

async function run() {
  if (!/^https:\/\/datewise-coach-staging\.[a-z0-9-]+\.workers\.dev$/.test(origin) ||
      !/^\d{13}\.[0-9a-f]{64}$/.test(credential)) throw new Error('Staging origin or probe credential unavailable');
  const guardOnly = process.env.DW_STAGING_GUARD_ONLY !== 'false';
  // `wrangler secret put` publishes a new Worker version; for a few seconds
  // the previous version (without the credential) still answers 404 NOT_FOUND.
  let check;
  let status = {};
  for (let attempt = 0; attempt < 12; attempt++) {
    check = await request('/__staging/guard');
    try {
      status = await check.json();
    } catch {
      status = {};
    }
    if (!(check.status === 404 && status.code === 'NOT_FOUND')) break;
    await new Promise((resolve) => setTimeout(resolve, 5000));
  }
  const safeCode = /^[A-Z_]{1,40}$/.test(status.code ?? '') ? status.code : 'NONE';
  const safeModel = status.model === model ? 'expected' : (typeof status.model === 'string' ? 'other' : 'none');
  console.log(`Staging guard check: HTTP ${check.status}, code ${safeCode}, model ${safeModel}, AI binding ${status.aiBinding === true}, remaining ${Number.isSafeInteger(status.remaining) ? status.remaining : 'unknown'}`);
  const knownStatuses = ['READY', 'GUARD_UNAVAILABLE', 'SERVICE_BUDGET_EXHAUSTED', 'INSUFFICIENT_TEST_HEADROOM'];
  if (guardOnly && knownStatuses.includes(status.code) && status.model === model) {
    const remaining = Number.isSafeInteger(status.remaining) ? status.remaining : 'unknown';
    console.log(`Staging guard ${status.code}, staging allowance ${remaining}, model ${model}, AI binding ${status.aiBinding === true}. No inference requested.`);
    if (status.code === 'GUARD_UNAVAILABLE' || status.aiBinding !== true) process.exitCode = 1;
    return;
  }
  if (knownStatuses.includes(status.code) && status.code !== 'READY') {
    throw new Error(status.code);
  }
  if (!check.ok || status.code !== 'READY' || status.aiBinding !== true || status.model !== model ||
      status.needed !== 870) throw new Error('Staging health, budget reservation or model mismatch');
  if (!Number.isSafeInteger(verifiedHeadroom) || verifiedHeadroom < status.needed ||
      !Number.isSafeInteger(status.remaining) || status.remaining < status.needed) {
    throw new Error('Verified shared allowance and staging budget must both cover the test');
  }
  const play = await macVoicePlayers();
  console.log(`Staging guard ready, ${status.remaining} neurons remaining, ${status.needed} reserved at most by the test plan. Model: ${model}`);
  for (let turn = 0; turn < 10; turn++) {
    if (new Date().toISOString().slice(0, 10) !== verifiedDate) throw new Error('Free allowance verification is for a different UTC day');
    const started = Date.now();
    const response = await request(`/__staging/coach?turn=${turn}`);
    if (!response.ok) {
      const body = await response.json();
      const code = ['GUARD_UNAVAILABLE', 'SERVICE_BUDGET_EXHAUSTED', 'DAILY_LIMIT', 'RATE_LIMITED', 'PROBE_TURN_ALREADY_USED'].includes(body.code)
        ? body.code : (body.error === 'Workers AI error' ? 'WORKERS_AI_ERROR' : 'OTHER');
      throw new Error(`Turn ${turn + 1} HTTP ${response.status} ${code}`);
    }
    const events = (await response.text()).split(/\r?\n/)
      .filter((line) => line.startsWith('data:')).map((line) => line.slice(5).trim());
    let reply = '';
    for (const event of events.slice(0, -1)) {
      const payload = JSON.parse(event);
      if (payload.error) throw new Error(`Turn ${turn + 1} provider stream reported an error`);
      if (typeof payload.response === 'string') reply += payload.response;
    }
    const characters = reply.trim().length;
    if (events.at(-1) !== '[DONE]' || characters < 10) throw new Error(`Turn ${turn + 1} incomplete reply`);
    const replyMs = Date.now() - started;
    let locale;
    try {
      locale = await play(reply, turn);
    } catch {
      throw new Error(`Turn ${turn + 1} native audio or playback failed`);
    }
    console.log(`Turn ${turn + 1}: complete reply in ${replyMs} ms, ${characters} characters, audible PCM and native playback (${locale})`);
  }
  console.log('10 consecutive authenticated live coaching replies and native playback passed');
}

run().catch((error) => {
  // Only errors created by this script are safe to report verbatim.
  const message = error.constructor === Error ? error.message : '';
  console.error(/^(Turn \d+ (HTTP \d+ [A-Z_]+|incomplete reply|provider stream reported an error|native audio or playback failed)|Native English or Spanish voice unavailable|Staging origin or probe credential unavailable|Staging health, budget reservation or model mismatch|Verified shared allowance and staging budget must both cover the test|GUARD_UNAVAILABLE|SERVICE_BUDGET_EXHAUSTED|INSUFFICIENT_TEST_HEADROOM|Free allowance verification is for a different UTC day)$/.test(message)
    ? message : 'Staging probe failed before a verified reply');
  process.exitCode = 1;
});
