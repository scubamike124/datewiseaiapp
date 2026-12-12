# DateWise release tests

Run on the candidate commit. These lanes use the public repository’s standard GitHub runners. They need no signing keys or provider allowance, and deploy nothing.

| Lane | What it verifies |
| --- | --- |
| **Tests** | Flutter screen and widget tests, routing, localization, accessibility, avatar timing, error and retry states, privacy and photo sharing, subscription UI, and the production web build. |
| **Backend tests** | Worker request and response contracts including authenticated chat/photo, limits, malformed input, error handling and the simulated four-coach scenarios. Locally: `node --test backend/*.test.mjs tool/live/*.test.mjs`. |
| **iOS simulator release E2E** | Existing Flutter integration test with native iOS speech output for all four coaches, rendered mouth/blink measurements, and English/Spanish restaurant navigation. The optional Maestro suite drives a clean debug install through bilingual onboarding, age confirmation, a simulated purchase, and each primary tab via the iOS accessibility tree. |
| **StoreKit E2E** | Existing Xcode XCTest and Apple StoreKit Test session for purchases, restores, cancellation, renewals, refunds and entitlement lifecycle. Uses the checked-in StoreKit configuration. |

Run Maestro locally from a Mac after booting an iPhone simulator with `tool/qa/maestro-ios.sh <UDID>`. The CLI version and download checksum are pinned in the simulator workflow. Download JUnit results and screenshots from its artifacts. For the promotional images, dispatch **Tests** with **Capture the English and Spanish App Store screenshot sets** enabled and download the resulting artifact.

Keep live evidence separate. The simulator uses deterministic coaching replies and a speech-recognition stand-in. The staging API harness requires an Apple Sandbox entitlement and verified shared Cloudflare headroom. Run the [bounded plan](LIVE_AI_TEST_PLAN.md#four-coach-check-within-normal-staging-quota) and use fictional data. Prefer iPhone voice evidence instead of repeating the same coach checks with text.

## iPhone check (five minutes)

1. Open the staging build in TestFlight and confirm the staging host in **You**. Speak one short prompt and a follow-up. Check that the coach hears you, uses the earlier detail, and moves its mouth in time with the voice.
2. Send one permitted sample photo and confirm the coach gives an actionable suggestion. Tap **Restore purchases** using the Sandbox account.
