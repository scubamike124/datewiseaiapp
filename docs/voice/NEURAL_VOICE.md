# On-device neural coach voice

On the phone, no server, no per-character fee. One model, Supertonic 3 (Supertone Inc.), run by sherpa-onnx (Apache-2.0) behind
the app's existing speech path. The model and its voices are **inside the app** (no download, no consent card, no prompt): ready
from the first launch, offline. If the model fails to load or to speak, the sentence is not spoken by any other voice: the reply stays on screen and the chat shows a short notice (owner rule, Dec 2026: Supertonic 3 only, no Apple voice backup; `test/supertonic_only_test.dart`).

Status (2026-12-14): the owner approved these four voices by ear from samples and in the web preview, which runs the same model and
voices in the browser. In this app they were built and run on a host (Linux x86-64) through the app's own code,
**not yet heard or timed on an iPhone**.

## What each coach uses

| Coach | Supertonic 3 voice | `sid` in the pack | Language code | Speed | Steps |
|---|---|---|---|---|---|
| Ava (English female) | F2 | 1 | `en` | 1.05 | 8 |
| Ethan (English male) | M4 | 8 | `en` | 1.05 | 8 |
| Sofía (Spanish female) | F1 | 0 | `es` | 1.05 | 8 |
| Diego (Spanish male) | M1 | 5 | `es` | 1.05 | 8 |

Diego is M1, not M4: M4 is Ethan (owner decision, 2026-12-14). Speed 1.05 and 8 steps are the settings of the approved samples.
Ava reading Spanish uses Sofía's voice, Ethan reading Spanish uses Diego's (same rule as the Apple voices). The table is pinned by
`test/neural_voice_test.dart`; changing a coach's voice is one line in `lib/services/neural_voice/neural_voices.dart`.

These replace the Piper voices (`en_US-arctic-medium`, `es_MX-claude-high`, `es_MX-ald-medium`), the English word list and the
Spanish phonemizer, which are removed. **The former release blocker is gone with them:** `es_MX-claude-high` (undocumented
lineage, internal TestFlight only) is no longer in the app.

## The pack

`sherpa-onnx-supertonic-3-tts-int8-2026-05-11.tar.bz2` from the `k2-fsa/sherpa-onnx` `tts-models` release (the same host the
earlier voices came from), 128,774,318 bytes, SHA-256 `82fa96f91c4ef8abaae3a14a3f4153facf88bed821d1f7331cec2700f432c427`,
pinned in `NeuralPack`. In the app (`assets/voices/supertonic-3/`, 145.3 MB, about 64 MB less than the Piper voices):

| File | Size |
|---|---|
| `duration_predictor.int8.onnx` | 3.7 MB |
| `text_encoder.int8.onnx` | 36.4 MB |
| `vector_estimator.int8.onnx` | 78.4 MB |
| `vocoder.int8.onnx` | 26.0 MB |
| `voice.bin` (the ten built-in voices), `tts.json`, `unicode_indexer.bin` | 0.8 MB |

What was checked against the publisher's own files (`huggingface.co/Supertone/supertonic-3`, revision `3cadd1ee`), on 2026-12-14:

- **Voices: identical.** Each of the ten voices in `voice.bin` equals the publisher's `voice_styles/<name>.json` number for number
  (maximum difference 0.0); order F1..F5 = 0..4, M1..M5 = 5..9.
- `duration_predictor` and `text_encoder` have the same sizes as the publisher's files.
- `vector_estimator` and `vocoder` are 8-bit ("int8") editions of the publisher's files (256.5 MB and 101.4 MB there). The web preview the
  owner approved runs the full-size files. Measured on the host, four takes per voice of one sentence: the difference between the 8-bit and the
  full-size edition (8.7-10.5 dB mean mel-spectrum difference) is the same size as the difference between two takes of the same edition
  (6.8-10.3 dB; the model adds fresh randomness every take), sentence lengths are identical, and the noise floor and treble share are equal
  within 3 dB. That is a measurement, not an ear: the owner hears it on the iPhone. If he hears a difference, sherpa-onnx also loads the
  publisher's full-size files (tested): the app then grows by about 250 MB.

## Licenses

| Part | License | Condition | In the app |
|---|---|---|---|
| Supertonic 3 model and built-in voices | BigScience Open RAIL-M (commercial use allowed) | keep the license with the model; its use restrictions (Attachment A) pass on to users | full text in `NOTICE` and the licenses page |
| Supertonic program | MIT, Copyright (c) 2025 Supertone Inc. | keep the notice | full text in `NOTICE` and the licenses page |
| sherpa-onnx | Apache-2.0 | keep the notice | named in `NOTICE`; full text collected by Flutter |
| ONNX Runtime | MIT | keep the notice | full text in `NOTICE` |

The pack's own `LICENSE` file is the MIT text; its README states the model is OpenRAIL-M. Open RAIL-M asks the distributor to pass the use
restrictions on to users: the full license is in the app's licenses page; whether the Terms of Service should also mention it is a question
for the owner's counsel. This is a reading of the published licenses, not legal advice. No espeak-ng, Piper, server-rendered voice or word-list data is in the app any more.

## Bundled in the app (no customer download)

- **Not in git.** The model files are ignored (`.gitignore`). `python3 tool/voices/fetch_voices.py` fetches the pack, checks its size and SHA-256
  against `neural_voices.dart` (any mismatch stops the build), rejects archive paths with `..`, and writes the seven files. Standard library Python, $0.
- **CI.** `ios-build.yml` and the `bundled-voices` job of `ios-sim-release-e2e.yml` run it before the build, then
  `fetch_voices.py --check-app <built .app>` proves each file inside the app is byte-identical to the verified fetch. Those workflow files call the
  script the same way as before and were not changed.
- **To do in `ios-build.yml` (needs a token with the Workflows permission, or the owner's edit):** remove the step "Release guard - the Sofia voice
  (es_MX-claude-high) is internal-TestFlight only" and the "INTERNAL TESTFLIGHT ONLY" lines of the "IPA size" step. They refer to a voice that is
  gone, and the guard fails every production (App Store candidate) build until it is removed.
- **How the app reads it.** `BundledVoices` points at `Runner.app/Frameworks/App.framework/flutter_assets/assets/voices/supertonic-3`: real files,
  opened by path with no copy.
- **Offline.** No file under `lib/services/neural_voice/` imports a network library (tested); the integration test blocks Dart's `HttpClient`.

## How it plugs in

`NeuralSpeechAudioBackend` implements the existing `SpeechAudioBackend` contract, so `DeviceVoiceService`, the lip-sync driver, the sentence
sequencer, hands-free listening and barge-in are unchanged, and `voice_service.dart` is untouched by the move to Supertonic 3.

Per sentence: remove what must not be read aloud (emoji, markdown marks; `speech_text.dart`), render in the background isolate, bring the quiet
output up to a speaking level (peak 0.9, at most 4x, the web preview's rule), send the measured loudness to the avatar, play. The model reads
numbers and both languages itself. One model serves all four voices, so changing coach or language never reloads it.

Retired rule (the Apple voice backup is switched off in the app, see the top of this page): a sentence was spoken by the Apple voice when the model is not in the app, is still loading (cold), fails, or is not audible within
**2.5 s**; two such misses in a row (four before the first success) turn the neural voice off until the app restarts. Opening a conversation loads the
model in the background.

Audio and the microphone: unchanged (`dw_pcm_player`, `AVAudioPlayer` in the app's one audio session). The audio is now 44.1 kHz.

Android and web: the factory returns null (guarded by platform), as before.

## Measured on the host (not an iPhone)

Linux x86-64 CPU, 2 threads, sherpa-onnx 2.0.4 through the app's own isolate/FFI code (`test/neural_voice_host_test.dart`, 2026-12-14).
Real-time factor = render seconds per second of speech.

| Voice | load | warm RTF | short sentence (2.2-2.5 s of speech) | long sentence (7-9 s of speech) |
|---|---|---|---|---|
| F2 (Ava) | 0.5 s | 0.21 | 572 ms | 1351 ms |
| M4 (Ethan) | shared | 0.22 | 567 ms | 1352 ms |
| F1 (Sofía) | shared | 0.20 | 707 ms | 1743 ms |
| M1 (Diego) | shared | 0.21 | 772 ms | 1869 ms |

Peak memory of the test process with the model loaded and all four voices used: about 480 MB (about 140 MB of that is the test runner). The Piper
voices needed about 100 MB, and rendered about four times faster. On an iPhone a long sentence may come close to the 2.5 s budget: check on the device
before changing the budget.

## Privacy manifest and policy

Unchanged: `ios/Runner/PrivacyInfo.xcprivacy` (file timestamp C617.1). The policy text (in-app and web, English and Spanish) said the voices are
"about 200 MB" of the app; it now says about 150 MB. Nothing else in the policy changed: speech is still made on the device and nothing is downloaded.

## Not verified

- Anything on an iPhone: sound, latency, memory, battery, the first-load time, echo cancellation in hands-free mode, barge-in feel.
- The Xcode/CocoaPods build (CI builds it).
- Android (guarded off; not run).
