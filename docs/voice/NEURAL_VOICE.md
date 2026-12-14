# On-device neural coach voice

On the phone, no server. Piper voices (MIT engine) run by sherpa-onnx (Apache-2.0) behind the app's existing
speech path. The four voices are **inside the app** (no download, no consent card, no prompt): ready from the first launch, offline.
If a bundled model fails to load or to speak, the sentence is spoken by the Apple voice exactly as before.

Status: built and tested on a host (Linux x86-64), **not heard or timed on an iPhone**. The owner judges the sound.

## What each coach uses

| Coach | Voice | Language | License of the training data | Pack |
|---|---|---|---|---|
| Ava (English female) | `en_US-arctic-medium`, speaker `clb` (sid 4) | American English | CMU ARCTIC licence (any use, commercial included); model fine-tuned from Hi-Fi TTS reader 92 (CC BY 4.0) | 80.3 MB |
| Ethan (English male) | `en_US-arctic-medium`, speaker `rms` (sid 1) | American English | same | 80.3 MB |
| Sofía (Spanish female) | `es_MX-claude-high` | Mexican Spanish (es-419) | Apache-2.0 (HirCoir Piper-TTS-Spanish), lineage undocumented: INTERNAL TESTFLIGHT ONLY | 67.2 MB |
| Diego (Spanish male) | `es_MX-ald-medium` | Mexican Spanish (es-419) | Unlicense / public domain (speaker "Aldo", Mexican) | 67.2 MB |

**Changed 2026-12-14 (owner: both English coaches sounded British).** Ava and Ethan were `en_US-kristin-medium` and `en_US-joe-medium`.
They are now two speakers of one multi-speaker model, `en_US-arctic-medium` (the Piper catalog's 18-speaker CMU ARCTIC voice, trained
with the `en-us` espeak voice), selected by the speaker id `NeuralVoice.speakerId` (passed to sherpa-onnx as `sid`). Each coach still
share ONE bundled copy of the pack (a speaker id picks the voice).

Ava reading Spanish uses Sofía's voice, Ethan reading Spanish uses Diego's (same rule as the Apple voices). Four coaches,
four different voices in their own language. English adds `lexicon-en-us.txt` (6.3 MB, shared by both English voices).
Licenses were read from each voice's `MODEL_CARD` in `rhasspy/piper-voices` on 2026-12-13 and again on 2026-12-14. **Not used because they are
non-commercial (CC BY-NC):** `en_US-ryan`, `en_US-hfc_female`, `en_US-hfc_male`, `en_US-l2arctic`. `en_US-amy` and
`en_US-kusal` say only "see URL" and were left out. `en_US-lessac` is under the Blizzard 2013 license and was left out, and so is every
voice fine-tuned from it: `en_US-joe` (its MODEL_CARD says "Finetuned from U.S. English lessac"; the earlier note here saying `rdh` was wrong),
`en_US-libritts_r`, `en_US-reza_ibrahim`.
Swapping a voice is one entry in `lib/services/neural_voice/neural_voices.dart` (id, URL, SHA-256, size, license, speed).

Components and licenses: Piper voices/models as above; sherpa-onnx 2.0.4 and its Flutter packages (Apache-2.0);
onnxruntime inside it (MIT). The iOS binary was inspected: it contains **no espeak-ng code** (only the message that espeak
is no longer used).

## Why not espeak (important)

Piper voices were trained on espeak-ng phonemes. espeak-ng and the only Flutter wrapper for it (`piper_phonemize`) are
**GPL-3.0**, which an App Store app cannot ship. sherpa-onnx 2.0.0 removed espeak-ng from its runtime. So:

- English: sherpa's own `lexicon-en-us.txt` (168,662 words; built from the Misaki word lists, Apache-2.0, plus CMUdict,
  phonemized once offline with espeak-ng; the app ships only the data). "or" and "her" are missing from that file and a
  missing word is silently skipped, so a few lines are appended after its checksum is verified
  (`NeuralVoices.englishLexiconSupplement`). A possessive such as "coach's" is read "coach".
- Spanish: no lexicon exists, so `spanish_phonemizer.dart` converts Spanish spelling to the phonemes the voices expect
  (own code, MIT-style, no GPL). Against espeak-ng (es-419) it matches 96.8 % of 2,159 words of the app's own Spanish text
  (these were used while tuning it) and **96.1 % of 387 words of held-out coach-style sentences** (98.7 % ignoring secondary
  stress and e/o quality). The held-out set and espeak's output are in `test/fixtures/neural_es_espeak_holdout.json`; the
  test fails below 94 %. Rare words and foreign words differ from espeak.
- Digits are spelled out in both languages (`spoken_numbers.dart`).

The lexicon is published with `overwrite: true` in the sherpa-onnx release; if its maintainers regenerate it the pinned
SHA-256 no longer matches, the download fails closed, and the Apple voice is used. Re-pin or copy it to the app's own
release assets when that happens.

## Bundled in the app (owner directive 2026-12-14: no customer download)

`assets/voices/` is part of the Flutter assets (`pubspec.yaml`) and holds, per model, `model.onnx` and `tokens.txt`, plus
`lexicon/lexicon-en-us.txt` (the English word list with the five added words appended). Ava and Ethan share
`en_US-arctic-medium` (one copy, two speaker ids), so there are three models:

| File | Size |
|---|---|
| `en_US-arctic-medium/model.onnx` (Ava, Ethan) | 76.7 MB |
| `es_MX-claude-high/model.onnx` (Sofía) | 62.9 MB |
| `es_MX-ald-medium/model.onnx` (Diego) | 63.1 MB |
| `lexicon/lexicon-en-us.txt` | 6.3 MB |
| total in the app | about 209 MB uncompressed |

- **Not in git.** The blobs are ignored (`.gitignore`). `python3 tool/voices/fetch_voices.py` fetches them from the same host as before
  (the `k2-fsa/sherpa-onnx` `tts-models` release assets), checks each archive's URL-pinned size and SHA-256 against
  `lib/services/neural_voice/neural_voices.dart` (the one source of truth; any mismatch stops the build), keeps only `model.onnx`,
  `tokens.txt` and `MODEL_CARD` (the GPL `espeak-ng-data` folder is not shipped), rejects archive paths with `..`, and writes the files. Standard
  library Python only, $0. Locally: run it once, then `flutter run` or `flutter test` (assets are bundled).
- **CI.** `ios-build.yml` (unsigned and signed jobs) and the new `bundled-voices` job of `ios-sim-release-e2e.yml` run it before the build, then
  `fetch_voices.py --check-app <built .app>` proves each file inside the app is byte-identical to the verified fetch.
  A build without the fetch has empty folders and speaks with the Apple voice only (it does not crash).
- **How the app reads them.** `BundledVoices` (`lib/services/neural_voice/bundled_voices.dart`) points at
  `Runner.app/Frameworks/App.framework/flutter_assets/assets/voices` (next to `Platform.resolvedExecutable`): real files, so sherpa-onnx opens them
  by path with no copy. A voice is installed when its model, tokens and (English) word list exist and are not empty.
- **Old downloads.** Earlier TestFlight builds downloaded voices into Application Support `neural_voices/`; the app deletes that folder at launch
  (best effort, in the background), so a cached copy can never shadow the bundled one (there is no download code left to read it).
- **No consent UI.** The chat card ("Download / Not now"), the Settings card, the `dw_neural_voice_declined` flag, the store (download, unpack, SHA check) and
  their English and Spanish strings were removed. `test/neural_voice_test.dart` fails if any of them returns.
- **Offline.** No file under `lib/services/neural_voice/` imports a network library (tested); the integration test blocks Dart's `HttpClient` while the
  voices speak.

### App size and Apple limits

Estimate until CI reports it (the `IPA size` step of the signed job and the unsigned job's `App size` row): the .app grows by about 209 MB; ONNX
files compress little: the same files measured 189 MB with zlib level 6 (model.onnx 71.1 + 58.4 + 58.4 MB, word list 1.3 MB), so the IPA grows by about 190 MB (a zip of the IPA is zlib too) on top of the sherpa-onnx framework (28 MB arm64). Apple's 4 GB limit is not close. The
200 MB over-the-air cellular limit is a prompt to confirm the download on cellular (not a block); this build is above it. Options if that matters:
int8 or smaller variants exist for some Piper voices but are NOT the pinned, verified models here and were not adopted; on-demand resources (App Store
hosted, automatic, no prompt) would shrink the first install but add native code and App Store hosting: not done, to keep this simple. Real numbers belong
in the PR once the CI build ran.

### Release checklist (internal TestFlight only while Sofía's voice is in the app)

`es_MX-claude-high` is inside the binary now. Before any EXTERNAL TestFlight group, App Review or App Store build: swap it (one catalog entry plus
`fetch_voices.py`) or get a written lineage answer. The signed workflow fails for `coach_backend=production` (an App Store candidate) with that message, and
every signed build prints "INTERNAL TESTFLIGHT ONLY" in its summary.

## How it plugs in (smallest diff)

`NeuralSpeechAudioBackend` implements the existing `SpeechAudioBackend` contract, so `DeviceVoiceService`, the lip-sync
driver, the sentence sequencer and barge-in are unchanged. `voice_service.dart` changes by about 35 lines: create the
backend, choose its start budget, pass the neural voice id, count misses. Everything else is new files under
`lib/services/neural_voice/` and the local plugin `packages/dw_pcm_player`.

Cold model: a sentence whose model is not in memory is spoken by the Apple voice at once (no wait), and the model loads in the background once; the next sentence is neural. Opening a conversation also loads the coach's installed voice in the background. A render that returns nothing because the model was unloaded meanwhile is not counted as a miss.

Per sentence: render (background isolate) → send the measured loudness to the avatar → play. A sentence is spoken by the
Apple voice when its voice pack is not on the device, or the neural voice fails, or it is not audible within **2.5 s**; two
such misses in a row (four before the first success) turn the neural voice off until the app restarts. `warmUp()` loads
the model when the person starts talking so the first sentence does not pay for the load.

Audio and the microphone: playback is `AVAudioPlayer` in the app's one audio session (plugin `dw_pcm_player`), **not a
second audio engine**. In hands-free mode (`DeviceSpeechService.audioSessionShared`) the plugin does not touch the
session, so the duplex listener's `.playAndRecord` voice-processing I/O keeps running. Outside hands-free it sets the
same ducking playback session the Apple voice uses and releases it 1.5 s after the last sentence. Barge-in calls
`stop()`, which stops the player at once and drops any sentence still rendering. Echo cancellation of this audio by the
voice-processing unit is **not verified** (needs an iPhone).

Android and web: the factory returns null (guarded by platform), so nothing changes there. Coach differences come from
different voices, not pitch or rate tricks (the neural path ignores the Apple pitch/rate).

## Measured on the host (not an iPhone)

Linux x86-64 CPU, 2 threads, sherpa-onnx 2.0.4 through the app's own isolate/FFI code
(`test/neural_voice_host_test.dart`, run on 2026-12-13). Real-time factor = render seconds per second of speech
(below 1 is faster than playback); warm RTF excludes the first sentence.

| Voice | load | warm RTF | first-sentence render | long sentence (7-8 s of speech) |
|---|---|---|---|---|
| en_US-arctic-medium, `clb` (Ava), 2026-12-14 | n/a (Python run: 0.05-0.06) | 0.05 | 145 ms (2.4 s) | 374 ms (7.8 s) |
| en_US-arctic-medium, `rms` (Ethan), 2026-12-14 | n/a | 0.05-0.07 | 128 ms (2.2 s) | 530 ms (8.1 s) |
| (replaced) en_US-kristin-medium | 2.2 s | 0.065 | 161 ms (2.0 s of speech) | 518 ms |
| (replaced) en_US-joe-medium | 2.2 s | 0.075 | 219 ms (1.8 s) | 475 ms |
| es_MX-claude-high | 1.2 s | 0.06-0.07 | 207 ms (2.2 s) | 554 ms |
| es_MX-ald-medium | 1.2 s | 0.07 | 198 ms (2.2 s) | 572 ms |

Models are read straight from the app bundle (nothing is unpacked on the phone). An iPhone will differ from the host in both
directions: ARM64 with NEON is fast, but it was not run. The 2.5 s budget applies to warm sentences only; a cold sentence is spoken by the Apple voice immediately.

Speaking pace at speed 1.0 was 150-215 words a minute (Joe the fastest); the per-voice `speed` values bring long
sentences to about 150-165 wpm, the pace the owner chose for the Apple voices. These are first guesses to set by ear.

Intelligibility check (a proxy, not a quality score): the synthesized sentences were transcribed with Whisper-tiny
(sherpa-onnx, int8, a weak recognizer) and compared with the text: word error rate Kristin 10.4 %, Joe 7.5 %, claude
11.8 %, ald 16.2 % on five sentences each (about 67 words). So both languages are understandable end to end; whether they
sound natural is for the owner's ear. WAVs can be regenerated with `NEURAL_VOICE_OUT=<folder> flutter test
test/neural_voice_host_test.dart` (see the file header).

## Accent evidence (2026-12-14): why Ava and Ethan sounded British, and what was verified

**What the owner heard (build 55384) cannot be pinned to one path from the repository alone** (the app does not log which path spoke). Two real causes were found,
one per path; both are fixed here.

1. **Neural path, Ava.** `en_US-kristin-medium` was trained with espeak-ng's plain **`en`** voice (`espeak.voice: "en"` in its `.onnx.json`), which is espeak's
   British RP default, not `en-us`. The app feeds that model the **en-us** lexicon. Measured on the host, Kristin is almost non-rhotic: with the app's own
   lexicon path, in the post-vocalic-r sentences ("The car is parked near the farm...", "Her sister heard that the bird flew...") only 3.2 % of voiced frames have a
   third formant below 2.1 kHz (r-coloured), against 25-40 % for the American voices below. (`john`, `norman`, `ljspeech`, `bryce` use the same `en` voice; john is
   as non-rhotic as Kristin at 1.7 %, the others garble words once fed en-us phonemes: word error 15-31 %.)
2. **Apple fallback, both coaches.** `CoachVoiceProfile` tried `en-US, en-GB, en-AU, en` in that order, listed the British voices Daniel, Arthur and Oliver as
   preferred male names, and `en` matched every English locale. A test pinned the result: on a stock iPhone (no en-US male voice installed besides the Eloquence
   robots) **Ethan was `com.apple.voice.compact.en-GB.Daniel`** (`test/voice_quality_test.dart`, "a real male voice in another English locale beats Eloquence Reed").
   Spanish tried `es-ES` and bare `es` (Spain) after es-MX, es-US, es-419.

`en_US-joe-medium` was NOT British on the neural path (rhotic; trained with `en-us`; 31.9 % low-F3 frames) but is fine-tuned from the excluded lessac voice, so it was replaced.

**Fix.** Ava and Ethan are CMU ARCTIC speakers `clb` and `rms` of `en_US-arctic-medium` (trained with `en-us`). The Apple fallback now tries **en-US only**
(`['en-US']`; no en-GB, en-AU or bare `en`) and Spanish **es-MX, es-US, es-419 only** (no es-ES, no bare `es`); Daniel, Arthur and Oliver are no longer preferred names.
Without an en-US voice of the coach's gender the system default for en-US is used (on a stock iPhone Ethan is then an American Eloquence voice such as Eddy, robotic
but not British; the chat already suggests downloading an Enhanced or Premium en-US voice). `test/neural_voice_test.dart` ("accent pins") pins the table: model, speaker,
locale, espeak voice, licence text; it fails if a `en_GB`/`en_AU`/`es_ES`/`es_AR` model, a `kristin/john/norman/ljspeech/joe/lessac` model, or an `en` espeak voice returns.

**How it was measured (Linux, CPU; no human listening).** Each candidate was run through the same sherpa-onnx code the app uses with the app's lexicon
(`lexicon-en-us.txt` plus the supplement), and through Piper's own phonemizer. Acoustic rhoticity was measured with Praat (parselmouth): third formant (F3) at the end
of "car, her, four, bird, star, door, sir, far" and its minimum in "park, water, farm, hurt, morning" (American /r/ pulls F3 down to about 1.5-2.1 kHz; British non-rhotic
vowels stay about 2.4-2.9 kHz), and the second formant (F2) of the vowel in "bath, dance, ask, class, after" (American /ae/ about 1.5-2.0 kHz; British back /a:/ about 1.1 kHz).
British reference voices (`en_GB-alba` female, `en_GB-alan` male) were measured the same way as a calibration.

| Voice (app path) | median F3, end of r-words (Hz) | min F3 (Hz) | BATH-vowel F2 (Hz) | low-F3 frames in r-sentences | verdict |
|---|---|---|---|---|---|
| reference `en_GB-alba` (British F) | 2343 | 2160 | n/a | n/a | non-rhotic |
| reference `en_GB-alan` (British M) | 2805 | 2231 | 1098 | n/a | non-rhotic, back vowel |
| old Ava `kristin` | 2370 | 2713 | 1912 | 3.2 % | non-rhotic (matches British F) |
| old Ethan `joe` | 1755 | 1649 | 1613 | 31.9 % | rhotic American |
| `john` (M, `en` voice) | 2030 | 2203 | 1598 | 1.7 % | weakly rhotic, word error 15 % |
| `norman` (M, `en` voice) | 2583 | 2030 | 1541 | 28 % | garbled with en-us phonemes (word error 31 %) |
| **new Ava `clb`** | 2069 | 1801 | 1928 | 23.7 % | rhotic American |
| **new Ethan `rms`** | 1663 | 1583 | 1595 | 24.0 % | rhotic American |
| `bdl` (M, alt) | 1706 | 1673 | 1628 | 12.0 % | rhotic American |
| `slt` (F, alt) | 2103 | 1902 | 1887 | 17.3 % | rhotic American |

Spanish: the Spanish text front end is the app's own (`spanish_phonemizer.dart`), which produces seseo and yeismo-style phonemes the es-419 voices were trained on, checked on
the test words: "zapatos" -> `sapatos` (s, not the Spain theta), "gracias" -> `ɣɾasjas`, "calle" -> `kajje`, "ciudad" -> `sjuðad`, "cena" -> `sena`. Both Spanish models declare
`espeak.voice: "es-419"` in their `.onnx.json` and `es_MX` in the MODEL_CARD; the Ald dataset is Mexican Spanish ("Speaker: Aldo"). `es_MX-claude-high` has no dataset
description, so its speaker's origin is the contributor's label only.

**Intelligibility (a proxy, not an accent test).** The synthesized audio was transcribed with Whisper-tiny (sherpa-onnx int8; English `tiny.en`, Spanish `tiny`), word error: new Ava `clb`
1.1 %, new Ethan `rms` 2.2 % (`bdl` 12.4 %, `slt` 4.5 %) on the 7 English test sentences (89 words); `claude` 1.6 %, `ald` 14.1 % on the 6 Spanish sentences. Whisper-tiny is a weak recognizer and cannot hear accent.

**Could NOT be verified without a human ear:** that the voices sound natural, that clb is "female but not robotic", how Ava and Ethan compare in warmth, and the accent by
ear (a free, small accent-ID model for synthesized speech was not found within the disk limit; the F3/F2 measurements above are a proxy for "rhotic, American vowels", not a
dialect classifier). Fine-tuned ARCTIC voices carry about 1 hour of each speaker (about 1,100 prompts), which may sound less rich than the old 11-hour Kristin. The owner judges
by ear on an iPhone. WAV samples: see the PR description (host scratch folder, not in the repository).

**Better Spanish female: none found.** A fresh search of `rhasspy/piper-voices` and Hugging Face found no Latin American Spanish female voice with a clean, documented licence
and lineage (community `HirCoir/*` voices have no dataset documentation; `es_AR-daniela` is fine-tuned from lessac; `es_ES-sharvard` is Spain-accented). `es_MX-claude-high` stays,
INTERNAL TESTFLIGHT ONLY, as before.

## Licenses: what was verified (2026-12-13)

From each voice's `MODEL_CARD` in `rhasspy/piper-voices` (read through Hugging Face) and the sherpa-onnx release:

- `en_US-arctic-medium` (Ava, Ethan): MODEL_CARD "Finetuned from the U.S. English hifi_tts_92 base model" (Hi-Fi TTS reader 92, Cori Samuel,
  trained from scratch on the Hi-Fi Multi-Speaker English TTS Dataset, NVIDIA, CC BY 4.0, LibriVox public-domain audiobooks: **attribution
  is in NOTICE and the in-app licenses page**). Speakers `clb` and `rms` are two of the seven original CMU ARCTIC speakers (awb, bdl, clb, jmk,
  ksp, rms, slt) whose CMU licence says "free for use for any purpose (commercial or otherwise)" if the notice is kept (it is, in NOTICE).
  The other eleven speakers in the model have no licence statement and are not used. `rms` is, as far as the CMU ARCTIC page is understood, a real, publicly known person's recorded voice (licence as above, but the owner may prefer a less
  recognisable voice); `en-m` can move to `bdl` (sid 7, also an original ARCTIC speaker) by changing `speakerId`.
- Former `en_US-kristin-medium` (trained from scratch on LibriVox, public domain) and `en_US-john-medium` / `norman` / `ljspeech`: all trained
  with espeak's plain `en` voice (British RP default), see "Accent evidence". Not used.
- `es_MX-ald-medium`: fine-tuned from `rdh` (CC0) on the Ald dataset (Unlicense; dataset card: "Speaker: Aldo", Mexican Spanish, 535 clips).
- **RELEASE BLOCKER (owner decision 2026-12-14): Sofía's current voice `es_MX-claude-high` is INTERNAL-TESTFLIGHT-ONLY.** The repository has no external-release build flag, so nothing in code enforces this; check before any external TestFlight or public submission.
- **A lineage answer or a swap for `es_MX-claude-high` is required before any external TestFlight or public release.** `es_MX-claude-high`: license Apache-2.0 as declared by the contributor (HirCoir). **Its MODEL_CARD says only "See URL"; the base checkpoint it was trained from is not documented**, so it cannot be shown that it was not fine-tuned from a restricted checkpoint (such as lessac). This is the one open licensing question. If the owner wants certainty, the replacement with a verified lineage is `es_ES-davefx-medium` (CC0, from `rdh`, male, Spain accent) or a Spanish female voice with documented terms once one exists; the swap is one catalog entry.
- None of the four is fine-tuned from `lessac` or from a CC BY-NC checkpoint, except that `claude-high`'s lineage is unknown (above). (Before 2026-12-14 this was wrong for `joe`.)
- English lexicon: the sherpa-onnx generator script states it is built from the Misaki word lists (hexgrad/misaki, repository licensed Apache-2.0) plus pronunciations phonemized with espeak-ng; the file's own header says "CMUDict + en_list + compounds". The Misaki README does not say where its dictionary entries come from, so the origin of those entries is not verified. Misaki is the text front end made for Kokoro; **no Kokoro model, voice, weights or code is used here, only that word list as data**. The CMU Pronouncing Dictionary has a BSD-style notice; the full CMU text is not reproduced in `NOTICE` (a link is given); add it if counsel requires.
- `NOTICE` (repository root) and the app's licenses page carry: sherpa-onnx (Apache-2.0), ONNX Runtime (MIT), Piper (MIT), the word list sources, and each voice's data license. A test keeps them identical. The sherpa_onnx package's own Apache-2.0 text is collected by Flutter automatically.

### The four bundled voices: license table (re-verified 2026-12-14 for bundling)

| Voice | Data and license | Lineage | Condition | In the app |
|---|---|---|---|---|
| `en_US-arctic-medium`, speaker `clb` (Ava) | CMU ARCTIC licence: "free for use for any purpose (commercial or otherwise)" | fine-tuned from Hi-Fi TTS reader 92 (NVIDIA Hi-Fi TTS, CC BY 4.0, LibriVox) | keep the CMU notice and disclaimer; CC BY 4.0 attribution, link and statement of changes | full CMU text and CC BY 4.0 notice in `NOTICE` and the licenses page |
| same model, speaker `rms` (Ethan) | same | same | same | same |
| `es_MX-ald-medium` (Diego) | Ald Mexican Spanish speech dataset, Unlicense (dataset card: "Speaker: Aldo", 535 clips, 1 h 33 min; checked 2026-12-14, no other condition) | fine-tuned from `rdh` (CC0, Flemish) | none | listed in `NOTICE` |
| `es_MX-claude-high` (Sofía) | Apache-2.0 as declared by the contributor (HirCoir) | **undocumented** | none known | listed in `NOTICE`; **INTERNAL TESTFLIGHT ONLY, release blocker** |

Engine and runtime: Piper (MIT), sherpa-onnx (Apache-2.0), ONNX Runtime (MIT), the English word list (Misaki Apache-2.0 plus CMUdict BSD-style), as before.
**Bundling changes no obligation:** the licences above govern copying and distributing the model files, which now happens inside the app instead of through a download;
the attribution already sits in the app's licenses page (the same text as `NOTICE`, kept identical by a test), which is the place a person can read it. The models are data
files, not executable code. The CMU and CC BY notices must stay in that page for as long as the models ship.

## Sofía's voice: license-clean female replacement research (2026-12-14)

Why: `es_MX-claude-high` has no documented lineage (above, kept unchanged). Sources read: `rhasspy/piper-voices` (`voices.json`, each voice's MODEL_CARD and `.onnx.json`), the `HirCoir/Piper-TTS-Spanish` Space (its README `license: apache-2.0` is the Space's license; it holds model files `es_MX-claude-14947-epoch-high`, `es_MX-cortana-...`, `es_MX-gevy-...`, `en_us-jarvis_ucm-high`, no dataset, no base checkpoint, no data license), the sherpa-onnx `tts-models` release (HTTP HEAD of each asset), Mimic3 voices `LICENSE`. The pinned `claude` pack was re-hashed on 2026-12-14 and still matches `ec33fb68...4721`.

| Candidate | Gender | Dataset and license | Voice license / lineage | Tier | Pack | sherpa-onnx pack | Verdict |
|---|---|---|---|---|---|---|---|
| es_MX-claude-high (current) | F | not documented ("See URL") | Apache-2.0 declared by contributor, base unknown | high | 67.2 MB | yes (in use) | lineage unproven: internal TestFlight only |
| es_ES-sharvard-medium, speaker `F` (sid 1) | F (speaker_id_map M=0, F=1) | Sharvard Spanish corpus, Univ. Edinburgh, CC BY 3.0 (attribution), 700 sentences per speaker, 0.94 h in total | fine-tuned from `hifi_tts_92` (Hi-Fi TTS, LibriVox, CC BY 4.0) | medium | 80.3 MB | yes (`vits-piper-es_ES-sharvard-medium`, SHA-256 `b30a7a83df0518f0ee1c7039506648cade99f1f9b498fc49ed2ced2e2536bb5a`, 80,318,184 bytes) | the only clean female; accent is Spain; unheard |
| es_AR-daniela-high | F | OpenSLR 61, CC BY-SA 4.0 | fine-tuned from `lessac` (Blizzard 2013 license, which this project already excludes) | high | 115.6 MB | yes | rejected: lessac lineage, ShareAlike |
| es_ES-mls_9972-low, mls_10246-low | not stated in the card | MLS Spanish (OpenSLR 94), CC BY 4.0 | fine-tuned from `ryan` (CC BY-NC-SA 4.0) | low | 63 MB | no sherpa pack found (404) | rejected: NC base, low quality |
| es_ES-davefx-medium | M | CC0 | from `rdh` (CC0) | medium | 67.2 MB | yes | clean but male (a fallback for Diego only) |
| es_ES-carlfm-x_low | M | public domain | from scratch | x_low | 26.5 MB | yes | male, x_low |
| es_MX-ald-medium (Diego, in use) | M | Unlicense | from `rdh` (CC0) | medium | 67.2 MB | yes | clean |
| Mimic3 es_ES m-ailabs_low (speakers `tux`, `victor_villarraza`, `karen_savage`) | `karen_savage` presumed F | M-AILABS, permissive BSD-style license incl. commercial use | trained on that data | low | 80.0 MB | yes (`vits-mimic3-es_ES-m-ailabs_low`) | license clean, quality low, gender unverified |
| Kokoro (Spanish `ef_dora`) | F | Apache-2.0 | n/a | n/a | 350 MB | yes | excluded by the owner (no Kokoro) |

Piper's other Spanish voices in `voices.json` (carlfm, davefx, ald, claude, daniela, mls_*, sharvard) are all listed above; no other Spanish female voice exists in that catalog. Meta MMS-TTS Spanish is CC BY-NC (not allowed). No other permissive, on-device Spanish female neural voice was found for sherpa-onnx.

**Recommendation.** No voice found equals `es_MX-claude-high` in measured quality AND has clean lineage. The best license-clean female trade-off is `es_ES-sharvard-medium` speaker F: documented data (CC BY 3.0) and base (CC BY 4.0), medium tier, but trained on about half an hour of speech, so it is likely less natural than `claude` (not measured: needs ears on an iPhone). It was NOT swapped in: (1) an unheard downgrade would risk the quality the owner required; (2) it needs three code changes that cannot be judged without hearing it: a speaker id (sid 1) passed to sherpa-onnx (`SherpaNeuralSynth` passes none today), the Spanish phonemizer retuned from es-419 (seseo) to the voice's `es` (distincion, `θ`), and a NOTICE line with the CC BY attribution (Sharvard, Hi-Fi TTS). Honest status: **`es_MX-claude-high` stays for INTERNAL TestFlight only; its lineage remains a release blocker for external TestFlight and public release** until the owner either accepts the contributor's Apache-2.0 declaration or approves the sharvard A/B by ear. To run the A/B: add the catalog entry (URL `https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/vits-piper-es_ES-sharvard-medium.tar.bz2`, the SHA-256 and size above), pass sid 1, adjust the phonemizer, then listen with `NEURAL_VOICE_OUT`.

## Privacy manifest

`ios/Runner/PrivacyInfo.xcprivacy` declares File timestamp C617.1 (stat on the bundled voice files inside the app's own container, and the sherpa-onnx framework, which ships no manifest and whose string table shows `stat`/`fstat`). Not declared because not found in `SherpaOnnxC` 2.0.4 or the app code: system boot time, disk space. The check was a string-table inspection, not a full symbol dump. The policy (in-app and web, English and Spanish) names GitHub as the download host (IP address visible), says speech is made on the device, packs are excluded from backup and removed in Settings; "Delete my data" does not remove them.

## Not verified

- Anything on an iPhone: sound, latency, memory (about 100 MB per loaded model; one model is kept resident and freed on a memory warning; reading the models from the bundle needs no copy),
  battery, the first-load time (a cold model loads in the background; that first sentence is spoken by the Apple voice), echo cancellation of this audio in hands-free mode, barge-in feel.
- The Xcode/CocoaPods build of `dw_pcm_player` and the sherpa_onnx_ios pod (CI builds it).
- Android behaviour (guarded off; not run).
- Whether the four voices are pleasant; whether Ava and Ethan (both English) and Sofía and Diego are easy to tell apart
  by ear (clb mean pitch about 181 Hz, rms about 96 Hz, claude about 186 Hz, ald about 153 Hz on the test sentences: the English pair is clearly apart, the Spanish pair less so).
