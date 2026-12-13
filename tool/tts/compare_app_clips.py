"""Checks that each WAV the app received from the Kokoro renderer in the simulator E2E is exactly what kokoro-onnx renders
for that request with the approved settings (Kokoro.create, 2 threads, trim on), on the same machine.

    python -I tool/tts/compare_app_clips.py <kokoro-clips dir> <kokoro-v1.0.int8.onnx> <voices-v1.0.bin>
"""
import json, sys, wave
from pathlib import Path

import numpy as np
import onnxruntime as ort
from kokoro_onnx import Kokoro

d, model, voices = Path(sys.argv[1]), sys.argv[2], sys.argv[3]
opts = ort.SessionOptions(); opts.intra_op_num_threads = 2; opts.inter_op_num_threads = 1
kok = Kokoro.from_session(ort.InferenceSession(model, sess_options=opts, providers=["CPUExecutionProvider"]), voices)
rows, ok = [], 0
for r in json.loads((d / "requests.json").read_text()):
    if "wav" not in r:
        continue
    with wave.open(str(d / Path(r["wav"]).name)) as w:
        app = np.frombuffer(w.readframes(w.getnframes()), "<i2")
        fmt = (w.getnchannels(), w.getsampwidth(), w.getframerate())
    lang = "es-419" if r["lang"] == "es" else "en-us"
    ref = (np.clip(kok.create(r["text"], voice=r["voice"], speed=r["speed"], lang=lang)[0], -1, 1) * 32767).astype("<i2")
    same = len(app) == len(ref) and bool((app == ref).all())
    ok += same
    rows.append({"wav": r["wav"], "voice": r["voice"], "speed": r["speed"], "lang": r["lang"], "format": fmt,
                 "seconds": round(len(app) / fmt[2], 3), "bit_identical_to_direct_render": same, "text": r["text"]})
for row in rows:
    print(json.dumps(row, ensure_ascii=False))
print(f"{ok}/{len(rows)} app clips bit-identical to a direct kokoro-onnx render")
sys.exit(0 if rows and ok == len(rows) else 1)
