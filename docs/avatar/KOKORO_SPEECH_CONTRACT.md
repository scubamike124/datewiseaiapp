# Kokoro TestFlight speech service

The standalone service in `backend/kokoro/server.mjs` uses the existing HTTP speech contract and a warm Kokoro-82M INT8 process. It is independent of both Amber Core and the DateWise chat Worker. It is intended for a single-replica internal TestFlight trial. It has not been deployed.

## Playback and access

`POST /v1/speech` accepts JSON with `text` (up to 1,000 characters), `voice`, `lang` and `speed` (0.6–1.3). The DateWise client sends its existing StoreKit entitlement in `X-DateWise-Entitlement`. The service validates the Apple signature, DateWise bundle and product, upgrade or revocation flags, and expiration. Only Sandbox transactions are accepted. This standalone trial does not receive App Store Server Notifications and must stay out of production.

Ava uses `af_bella`, Ethan `am_michael`, Sofía `ef_dora` and Diego `em_alex` in both languages. English uses `en-us`, and Spanish (`es` on the wire) uses the Latin American `es-419` phonemizer. Fixed presets were exercised in both languages. Perceived identity, naturalness and regional pronunciation still require listening approval.

The response supplies `timeline` and a same-origin, random audio URL. The audio is mono PCM WAV with byte-range support for iOS playback. The capability URL expires after one minute. Audio stays in process memory, with at most 16 live clips. The 25 Hz mouth timing uses the rendered PCM, not word or phoneme timestamps. The client anchors playback on the player's start event. If Kokoro fails before playback, DateWise uses Apple speech with its own timing and backs off before retrying Kokoro. An interrupted partial clip is not replayed over the top.

## Usage and budget

The service allows one job in flight and enforces a four-second render deadline. A timeout stops the renderer and leaves health checks unready. A persistent SQLite ledger charges characters before inference, including failed attempts, and enforces the UTC daily total across restarts. The daily budget defaults to zero. Usage logs contain date, character and request counts, and render milliseconds. They do not include the text, receipt, clip URL, or bytes. This caps work, not Railway standby charges.

For a future verified-capacity Railway trial, build with `backend/kokoro/Dockerfile` from the repository root. Use one replica, a writable persistent volume at `/data`, the HTTPS proxy, and the health route `/health`. Enable a bounded `KOKORO_DAILY_CHARACTERS` only after the host budget is verified. A genuine Sandbox receipt and an eight-clip smoke run are required before a TestFlight upload. The current iOS workflow additionally requires the verified HTTPS `DW_KOKORO_SPEECH_URL`, staging coach backend, and the avatar audio input. Keep App Store submission disabled.

## Reproducing local verification

Run `node backend/kokoro/server.mjs` on loopback with `KOKORO_MODEL`, `KOKORO_VOICES`, `KOKORO_PYTHON`, an isolated writable `KOKORO_USAGE_DB`, and `KOKORO_DAILY_CHARACTERS=600`. For local testing only, put the same synthetic string of at least 32 characters in the server's `KOKORO_LOCAL_TEST_TOKEN` and the smoke runner's `KOKORO_TEST_ENTITLEMENT`. The synthetic credential is ignored on all non-loopback binds.

```sh
python3 backend/kokoro/smoke.py http://127.0.0.1:8788 --check-budget
```

The local run returned eight WAVs in 0.91–1.89 seconds per request, median 1.51 seconds. It checked rejected unauthenticated requests, HTTP byte ranges, measured mouth-frame alignment against the served PCM, and refusal when the input would exceed the daily budget. Physical iPhone lip synchronization, real Sandbox credentials against a hosted service, and WAN latency remain unverified.

No Railway account or service billing data was available to verify spare capacity or quote an exact incremental monthly cost. The repository's historical planning model uses $0.002 per generated audio minute before standby, storage or transfer. The local test incurred no additional hosting charge. Do not use Amber Core capacity to make up a shortfall.
