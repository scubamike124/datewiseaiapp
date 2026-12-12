// Runs only synthetic conversations against the isolated staging Worker.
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
  if (new Date().toISOString().slice(0, 10) !== verifiedDate) throw new Error('Free allowance verification is for a different UTC day');
  const check = await request('/__staging/guard');
  const status = await check.json();
  if (['GUARD_UNAVAILABLE', 'SERVICE_BUDGET_EXHAUSTED', 'INSUFFICIENT_TEST_HEADROOM'].includes(status.code)) {
    throw new Error(status.code);
  }
  if (!check.ok || status.code !== 'READY' || status.aiBinding !== true || status.model !== model ||
      status.needed !== 870) throw new Error('Staging health, budget reservation or model mismatch');
  if (!Number.isSafeInteger(verifiedHeadroom) || verifiedHeadroom < status.needed ||
      !Number.isSafeInteger(status.remaining) || status.remaining < status.needed) {
    throw new Error('Verified shared allowance and staging budget must both cover the test');
  }
  console.log(`Staging guard ready, ${status.remaining} neurons remaining, ${status.needed} reserved at most by the test plan. Model: ${model}`);
  for (let turn = 0; turn < 10; turn++) {
    if (new Date().toISOString().slice(0, 10) !== verifiedDate) throw new Error('Free allowance verification is for a different UTC day');
    const started = Date.now();
    const response = await request(`/__staging/coach?turn=${turn}`);
    if (!response.ok) {
      const body = await response.json();
      const code = ['GUARD_UNAVAILABLE', 'SERVICE_BUDGET_EXHAUSTED', 'DAILY_LIMIT', 'RATE_LIMITED'].includes(body.code)
        ? body.code : 'OTHER';
      throw new Error(`Turn ${turn + 1} HTTP ${response.status} ${code}`);
    }
    const events = (await response.text()).split(/\r?\n/)
      .filter((line) => line.startsWith('data:')).map((line) => line.slice(5).trim());
    let characters = 0;
    for (const event of events.slice(0, -1)) {
      const payload = JSON.parse(event);
      if (payload.error) throw new Error(`Turn ${turn + 1} provider stream reported an error`);
      if (typeof payload.response === 'string') characters += payload.response.trim().length;
    }
    if (events.at(-1) !== '[DONE]' || characters < 10) throw new Error(`Turn ${turn + 1} incomplete reply`);
    console.log(`Turn ${turn + 1}: complete reply, ${characters} characters in ${Date.now() - started} ms`);
  }
  console.log('10 consecutive authenticated live coaching replies passed');
}

run().catch((error) => {
  // Only errors created by this script are safe to report verbatim.
  const message = error.constructor === Error ? error.message : '';
  console.error(/^(Turn \d+ (HTTP \d+ [A-Z_]+|incomplete reply|provider stream reported an error)|Staging origin or probe credential unavailable|Staging health, budget reservation or model mismatch|Verified shared allowance and staging budget must both cover the test|GUARD_UNAVAILABLE|SERVICE_BUDGET_EXHAUSTED|INSUFFICIENT_TEST_HEADROOM|Free allowance verification is for a different UTC day)$/.test(message)
    ? message : 'Staging probe failed before a verified reply');
  process.exitCode = 1;
});
