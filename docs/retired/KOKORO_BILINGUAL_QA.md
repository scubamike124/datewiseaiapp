> **RETIRED. Kokoro is retired** (owner's permanent decision, 2026-12-14). The coaches speak with the Supertonic 3 voices inside the app; no Kokoro code, server, setting or build step exists any more. This page is kept only as history. Do not follow it.

# DateWise Kokoro bilingual voice evaluation

This local evidence uses Kokoro-82M v1.0 INT8 and `kokoro-onnx==0.6.1`. The preview contains the same preset for each coach in both languages, with Latin American and default Spanish versions of the same lines. This tests whether the preset stays recognizable across languages. It does not establish perceived identity or replace a listening approval.

| Coach | Fixed preset | Listening target | English render | Latin American Spanish render |
| --- | --- | --- | ---: | ---: |
| Ava | `af_bella` | Warm and quietly confident | 2.18 s | 2.24 s |
| Ethan | `am_michael` | Relaxed and matter-of-fact | 2.07 s | 2.46 s |
| Sofía | `ef_dora` | Warm, encouraging and expressive | 1.36 s | 1.92 s |
| Diego | `em_alex` | Calm, direct and reassuring | 1.39 s | 1.53 s |

This sample run used two ONNX CPU threads. Clips were 3.24–5.48 seconds long. Model load took 0.97 seconds. Rendering used 2.72–4.92 CPU-seconds per clip, or 0.80–1.18 CPU-seconds per second of speech. These are sequential local timings before transport, buffering and playback. They do not measure production capacity.

The Spanish comparison changes only the phonemizer locale from `es` to `es-419`. In the local phoneme output, `gracias` and `cita` use /s/ with `es-419` instead of /θ/ with `es`. This verifies a Latin American pronunciation change. Listen for natural questions and Mexican Spanish before accepting the samples.

The INT8 model exports audio only. The script measures 25 Hz RMS from the actual PCM for jaw-motion evaluation. The existing app contract uses audio levels. Phoneme closures and output latency still need to be checked on a physical device using the neural playback path and its Apple fallback.

The local run used no metered provider calls and had no additional hosting charge. Production cost is unmeasured. There is no authorized renderer target or billing evidence to establish spare capacity. Measure the existing host’s warm and cold latency, CPU, memory, transfer and billed usage during a bounded test. Include idle service use and concurrent load when projecting cost, then check that the projected usage fits the existing allowance before turning on traffic.

To reproduce, install `kokoro-onnx==0.6.1` in an isolated Python environment and use FFmpeg. Use the official [Kokoro ONNX v1.0 assets](https://github.com/thewh1teagle/kokoro-onnx/releases/tag/model-files-v1.0). The model SHA-256 tested was `6e742170d309016e5891a994e1ce1559c702a2ccd0075e67ef7157974f6406cb`. The voice pack SHA-256 was `bca610b8308e8d99f32e6fe4197e7ec01679264efed0cac9140fe9c29f1fbf7d`.

```sh
python tool/avatar/eval/kokoro_bilingual.py \
  --model kokoro-v1.0.int8.onnx --voices voices-v1.0.bin --out /tmp/datewise-voice-qa
```
