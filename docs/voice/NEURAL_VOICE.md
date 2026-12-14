# On-device neural coach voice

On the phone, no server. Piper voices (MIT engine) run by sherpa-onnx (Apache-2.0) behind the app's existing
speech path. Until a voice is downloaded, or if it fails, every sentence is spoken by the Apple voice exactly as before.

Status: built and tested on a host (Linux x86-64), **not heard or timed on an iPhone**. The owner judges the sound.

## What each coach uses

| Coach | Voice | Language | License of the training data | Pack |
|---|---|---|---|---|
| Ava (English female) | `en_US-kristin-medium` | English | Public domain (LibriVox) | 67.3 MB |
| Ethan (English male) | `en_US-joe-medium` | English | CC0 (OHF-Voice voice-datasets) | 67.2 MB |
| Sofía (Spanish female) | `es_MX-claude-high` | Mexican Spanish | Apache-2.0 (HirCoir Piper-TTS-Spanish) | 67.2 MB |
| Diego (Spanish male) | `es_MX-ald-medium` | Mexican Spanish | Unlicense / public domain | 67.2 MB |

Ava reading Spanish uses Sofía's voice, Ethan reading Spanish uses Diego's (same rule as the Apple voices). Four coaches,
four different voices in their own language. English adds `lexicon-en-us.txt` (6.3 MB, shared by both English voices).
Licenses were read from each voice's `MODEL_CARD` in `rhasspy/piper-voices` on 2026-12-13. **Not used because they are
non-commercial (CC BY-NC):** `en_US-ryan`, `en_US-hfc_female`, `en_US-hfc_male`, `en_US-l2arctic`. `en_US-amy` and
`en_US-kusal` say only "see URL" and were left out. `en_US-lessac` is under the Blizzard 2013 license and was left out.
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

## Download, checking, install

**Default experience (chat).** When a person is in a conversation with a coach whose voice (in the coach's language) is not on the
phone, a consent card appears above the composer (`lib/avatar/neural_voice_offer.dart`, English and Spanish): what it is, the size,
Wi-Fi advice, a mobile-data warning when iOS reports an expensive connection, and Download / Not now. Nothing downloads without the
tap. Only that coach's voice is fetched (never all four; the shared English word list only with an English voice). The conversation
is never held up: until the pack is installed every sentence is spoken by the Apple voice, then the neural voice takes over from
the next sentence (never mid-sentence). Progress and Cancel show on the card. "Not now" is remembered (`dw_neural_voice_declined`);
the card then appears only in Settings. The card is hidden while the keyboard is open.

Settings › "Natural coach voice (on your phone)" opens a card: what it is, about 70 MB per coach voice, Wi-Fi advised, one
row per coach with Download / progress / Cancel / Ready / Remove (English and Spanish text). Nothing downloads without a tap.

- HTTPS only, from the GitHub release assets of `k2-fsa/sherpa-onnx` (`tts-models`), SHA-256 pinned per file; a mismatch
  deletes the file and installs nothing; a download larger than pinned is stopped; a stalled connection times out.
- Redirects are followed by hand and every hop must be HTTPS. Unpacked in a background isolate (bzip2 to a temporary tar on disk, then entries streamed out, so the 63 MB model is never held whole) into a temporary folder, renamed into place only when complete. A pack with an absolute path or a `..` segment is refused whole; links are skipped. Only `model.onnx`,
  `tokens.txt` and `MODEL_CARD` are kept (the GPL `espeak-ng-data` folder in each pack is dropped).
- Stored in Application Support, marked "exclude from backup" (re-downloadable). About 64 MB on disk per voice.
- Not bundled (each pack is far above the 30 MB limit). The iOS binary grows by the sherpa-onnx framework (28 MB arm64,
  before App Store compression). On Android the sherpa-onnx native libraries are in the build (arm64 30 MB uncompressed,
  other ABIs more) but the voice is switched off there (see below).

## How it plugs in (smallest diff)

`NeuralSpeechAudioBackend` implements the existing `SpeechAudioBackend` contract, so `DeviceVoiceService`, the lip-sync
driver, the sentence sequencer and barge-in are unchanged. `voice_service.dart` changes by about 35 lines: create the
backend, choose its start budget, pass the neural voice id, count misses. Everything else is new files under
`lib/services/neural_voice/`, `lib/avatar/neural_voice_sheet.dart`, and the local plugin `packages/dw_pcm_player`.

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
| en_US-kristin-medium | 2.2 s | 0.065 | 161 ms (2.0 s of speech) | 518 ms |
| en_US-joe-medium | 2.2 s | 0.075 | 219 ms (1.8 s) | 475 ms |
| es_MX-claude-high | 1.2 s | 0.06-0.07 | 207 ms (2.2 s) | 554 ms |
| es_MX-ald-medium | 1.2 s | 0.07 | 198 ms (2.2 s) | 572 ms |

Unpacking the 67 MB pack (pure-Dart bzip2 + tar) took 9-12 s on the host, once per voice. An iPhone will differ in both
directions: ARM64 with NEON is fast, but it was not run. The 2.5 s budget applies to warm sentences only; a cold sentence is spoken by the Apple voice immediately.

Speaking pace at speed 1.0 was 150-215 words a minute (Joe the fastest); the per-voice `speed` values bring long
sentences to about 150-165 wpm, the pace the owner chose for the Apple voices. These are first guesses to set by ear.

Intelligibility check (a proxy, not a quality score): the synthesized sentences were transcribed with Whisper-tiny
(sherpa-onnx, int8, a weak recognizer) and compared with the text: word error rate Kristin 10.4 %, Joe 7.5 %, claude
11.8 %, ald 16.2 % on five sentences each (about 67 words). So both languages are understandable end to end; whether they
sound natural is for the owner's ear. WAVs can be regenerated with `NEURAL_VOICE_OUT=<folder> flutter test
test/neural_voice_host_test.dart` (see the file header).

## Licenses: what was verified (2026-12-13)

From each voice's `MODEL_CARD` in `rhasspy/piper-voices` (read through Hugging Face) and the sherpa-onnx release:

- `en_US-kristin-medium`: trained from scratch on LibriVox recordings (public domain). Not fine-tuned from any other model.
- `en_US-joe-medium`: fine-tuned from the `rdh` base model (Flemish, CC0) on OHF-Voice data (CC0).
- `es_MX-ald-medium`: fine-tuned from `rdh` (CC0) on the Ald dataset (Unlicense).
- **RELEASE BLOCKER (owner decision 2026-12-14): Sofía's current voice `es_MX-claude-high` is INTERNAL-TESTFLIGHT-ONLY.** The repository has no external-release build flag, so nothing in code enforces this; check before any external TestFlight or public submission.
- **A lineage answer or a swap for `es_MX-claude-high` is required before any external TestFlight or public release.** `es_MX-claude-high`: license Apache-2.0 as declared by the contributor (HirCoir). **Its MODEL_CARD says only "See URL"; the base checkpoint it was trained from is not documented**, so it cannot be shown that it was not fine-tuned from a restricted checkpoint (such as lessac). This is the one open licensing question. If the owner wants certainty, the replacement with a verified lineage is `es_ES-davefx-medium` (CC0, from `rdh`, male, Spain accent) or a Spanish female voice with documented terms once one exists; the swap is one catalog entry.
- None of the four is fine-tuned from `lessac` or from a CC BY-NC checkpoint, except that `claude-high`'s lineage is unknown (above).
- English lexicon: the sherpa-onnx generator script states it is built from the Misaki word lists (hexgrad/misaki, repository licensed Apache-2.0) plus pronunciations phonemized with espeak-ng; the file's own header says "CMUDict + en_list + compounds". The Misaki README does not say where its dictionary entries come from, so the origin of those entries is not verified. Misaki is the text front end made for Kokoro; **no Kokoro model, voice, weights or code is used here, only that word list as data**. The CMU Pronouncing Dictionary has a BSD-style notice; the full CMU text is not reproduced in `NOTICE` (a link is given); add it if counsel requires.
- `NOTICE` (repository root) and the app's licenses page carry: sherpa-onnx (Apache-2.0), ONNX Runtime (MIT), Piper (MIT), the word list sources, and each voice's data license. A test keeps them identical. The sherpa_onnx package's own Apache-2.0 text is collected by Flutter automatically.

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

`ios/Runner/PrivacyInfo.xcprivacy` now declares File timestamp C617.1 (stat on the voice packs in the app's own container, and the sherpa-onnx framework, which ships no manifest and whose string table shows `stat`/`fstat`). Not declared because not found in `SherpaOnnxC` 2.0.4 or the app code: system boot time, disk space. The check was a string-table inspection, not a full symbol dump. The policy (in-app and web, English and Spanish) names GitHub as the download host (IP address visible), says speech is made on the device, packs are excluded from backup and removed in Settings; "Delete my data" does not remove them.

## Not verified

- Anything on an iPhone: sound, latency, memory (about 100 MB per loaded model; one model is kept resident and freed on a memory warning; unpacking is streamed),
  battery, the first-load time, echo cancellation of this audio in hands-free mode, barge-in feel.
- The Xcode/CocoaPods build of `dw_pcm_player` and the sherpa_onnx_ios pod (CI builds it).
- Android behaviour (guarded off; not run).
- Whether the four voices are pleasant; whether Ava and Ethan (both English) and Sofía and Diego are easy to tell apart
  by ear (they are four different recordings, so they should be).
