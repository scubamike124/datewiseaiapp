# Kokoro TestFlight speech service

The standalone service in `backend/kokoro/server.mjs` uses the existing HTTP speech contract and an on-demand Kokoro-82M INT8 process. It is independent of both Amber Core and the DateWise chat Worker. It is intended for a single-replica internal TestFlight trial. It has not been deployed.

## Playback and access

`POST /v1/speech` accepts JSON with `text` (up to 1,000 characters), `voice`, `lang` and `speed` (0.6–1.3). The DateWise client sends its existing StoreKit entitlement in `X-DateWise-Entitlement`. The service validates the Apple signature, DateWise bundle and product, upgrade or revocation flags, and expiration. Only Sandbox transactions are accepted. This standalone trial does not receive App Store Server Notifications and must stay out of production.

Ava uses `af_bella`, Ethan `am_michael`, Sofía `ef_dora` and Diego `em_alex` in both languages. English uses `en-us`, and Spanish (`es` on the wire) uses the Latin American `es-419` phonemizer. Fixed presets were exercised in both languages. Perceived identity, naturalness and regional pronunciation still require listening approval.

The response supplies `timeline` and a same-origin, random audio URL. The audio is mono PCM WAV with byte-range support for iOS playback. The capability URL expires after one minute. Audio stays in process memory, with at most 16 live clips. The 25 Hz mouth timing uses the rendered PCM, not word or phoneme timestamps. The client anchors playback on the player's start event. If Kokoro fails before playback, DateWise uses Apple speech with its own timing and backs off before retrying Kokoro. An interrupted partial clip is not replayed over the top.

## Usage and budget

The service renders one job at a time, in arrival order, and queues up to two more (`KOKORO_MAX_QUEUED`); beyond that it answers 503. The app asks for the next sentence while the current one plays, so a second request is normal. Startup has its own deadline (`KOKORO_STARTUP_TIMEOUT_MS`, default 20 seconds). Each render has a deadline of 3 seconds plus 40 ms per character, at most 20 seconds (`KOKORO_RENDER_BASE_MS`, `KOKORO_RENDER_MS_PER_CHAR`). Build 55319 used one four-second deadline for startup and render together: a 150-character sentence took 4.2 seconds on a 4-core machine, and a cold start on the host could not fit, so the engine was killed and the next turn started cold again. A render or startup timeout stops the child; the next admitted request starts a fresh one. The engine starts only after authentication, input validation, and budget reservation, or on an authenticated `POST /v1/warm` (below). It stays loaded for five minutes without a render (`KOKORO_ENGINE_IDLE_MS`, default 300,000; it was 45 seconds, so most conversation turns paid a cold start). Railway still sleeps the whole service when it is idle. The health route checks that the service has opened its usage ledger, can read its model files, and has a nonzero configured budget. It does not load the engine. A persistent SQLite ledger charges characters before inference, including failed attempts, and enforces the UTC daily total across restarts. The daily budget defaults to zero. The persistent ledger also enforces a 3,000-character trial cap by default (KOKORO_TRIAL_CHARACTERS), across UTC date changes and restarts. Usage logs contain date, character and request counts, and render milliseconds. They do not include the text, receipt, clip URL, or bytes. This caps work, not Railway standby charges.

`POST /v1/warm` takes the same `X-DateWise-Entitlement` header and no body. It starts the engine if it is not running and answers 202 `{"ready": false}` while the model loads, or 200 `{"ready": true}`. Nothing is rendered or charged. The app calls it when the user starts talking in voice mode (at most once a minute), so the model loads while the user speaks and the coach thinks.

The app reads a reply aloud while it streams: each sentence is sent as soon as it is complete, and a long first sentence is cut at its first comma after 20 characters, so the first audio renders quickly. A build with `DW_REQUIRE_KOKORO` waits up to 10 seconds for a sentence to start (5 seconds otherwise) and retries Kokoro on the next reply instead of backing off for 30 seconds.

For a future verified-capacity Railway trial, use `backend/kokoro/railway.toml` on a separate DateWise speech service with the repository root as its build context. The config uses one replica and enables Railway Serverless sleep. Use a writable persistent volume at `/data` and Railway HTTPS. Avoid recurring external probes during the idle trial. Verify the Railway sleep and wake behavior in service metrics. Enable a bounded `KOKORO_DAILY_CHARACTERS` only after the host budget is verified. A genuine Sandbox receipt and an eight-clip smoke run are required before a TestFlight upload. The current iOS workflow additionally requires the verified HTTPS `DW_KOKORO_SPEECH_URL`, staging coach backend, and the avatar audio input. Enable `require_kokoro` to reject a missing, invalid, or unhealthy endpoint before signing. Health is a build preflight and does not replace verified Sandbox synthesis. Keep App Store submission disabled.

## Reproducing local verification

Run `node backend/kokoro/server.mjs` on loopback with `KOKORO_MODEL`, `KOKORO_VOICES`, `KOKORO_PYTHON`, an isolated writable `KOKORO_USAGE_DB`, and `KOKORO_DAILY_CHARACTERS=600`. For local testing only, put the same synthetic string of at least 32 characters in the server's `KOKORO_LOCAL_TEST_TOKEN` and the smoke runner's `KOKORO_TEST_ENTITLEMENT`. The synthetic credential is ignored on all non-loopback binds.

```sh
python3 backend/kokoro/smoke.py http://127.0.0.1:8788 --check-budget
```

The local run returned eight WAVs in 0.91–1.89 seconds per request, median 1.51 seconds. It checked rejected unauthenticated requests, HTTP byte ranges, measured mouth-frame alignment against the served PCM, and refusal when the input would exceed the daily budget. Physical iPhone lip synchronization, real Sandbox credentials against a hosted service, and WAN latency remain unverified.

Focused idle verification generated two cold Spanish clips in 2.71 and 3.55 seconds. An unauthorized request did not launch the child. The child exited after the configured test idle interval, the clip remained playable, and both renders were charged to SQLite. The local cold times exclude Railway wake time. Measure the first playable audio from Railway against the existing five-second iOS fallback watchdog before upload.

### Illustrative hosting cost

A small trial with 30 daily wake windows of 10 minutes each, 0.5 GB average memory while awake, 1,000 requests at 2 vCPU-seconds and three seconds of WAV each, and 1 GB of provisioned storage is about **$0.21/month in gross usage** at planning rates of $10 per GB-month of RAM, $20 per vCPU-month, $0.15 per GB-month of volume storage, and $0.05 per GB of egress. The estimate excludes incidental CPU, taxes, and any account-specific rates. As a sensitivity check, 0.5 GB held awake continuously would be about $5/month for RAM alone. The current workspace cannot confirm Railway billing or remaining Hobby included usage, so the incremental invoice cost is unknown. The agent limit is separate from service billing. [Railway pricing](https://railway.com/pricing)

## Offline iOS candidate

Sherpa-ONNX 1.12.40 ran Kokoro v1.0 INT8 with two CPU threads on Linux using the same four coach presets and the same English and Latin American Spanish locales. All eight clips contained distinct, finite 24 kHz audio. The model loaded in about 0.91–1.36 seconds per language and rendered each short phrase in 2.26–4.63 seconds across two runs. Process peak RSS was about 361 MiB across the trial. The distribution archive is about 126 MiB compressed. These figures characterize the Linux candidate. Measure cold and warm playback, memory, and visible mouth alignment on physical iPhones before selecting it.

Run `python backend/kokoro/benchmark_offline.py /path/to/kokoro-int8-multi-lang-v1_0` with `sherpa-onnx==1.12.40` and NumPy. The published model archive used in the trial has SHA-256 `72c347230107ef8a31098ec4d468a605244beef5f1ed00db97efa13518800653`. The Sherpa iOS pod declares iOS 13, while DateWise targets iOS 15. The distribution must also satisfy the eSpeak NG GPLv3 obligations for the bilingual phonemizer. The Swift MLX/Core ML candidate requires iOS 17 and documents English text-to-phoneme support. Spanish voice embeddings alone cannot pronounce Spanish input.

On-device inference would avoid speech hosting and per-request transport. The hosted renderer has the stronger measured warm latency in local trials and reuses the current playback integration. Live Railway latency and incremental cost remain unknown. Railway access must establish capacity and cost, and a physical iPhone test must establish offline latency and voice quality. Apple speech remains emergency fallback.
