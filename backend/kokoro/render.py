"""Warm, single-request Kokoro process. The parent owns authentication and budgets."""

import base64
import io
import json
import sys
import wave

import numpy as np
import onnxruntime as ort
from kokoro_onnx import Kokoro

options = ort.SessionOptions()
options.intra_op_num_threads = 2
options.inter_op_num_threads = 1
session = ort.InferenceSession(sys.argv[1], sess_options=options, providers=["CPUExecutionProvider"])
engine = Kokoro.from_session(session, sys.argv[2])
print(json.dumps({"ready": True}), flush=True)

for line in sys.stdin:
    try:
        request = json.loads(line)
        locale = "es-419" if request["lang"] == "es" else "en-us"
        samples, rate = engine.create(
            request["text"], request["voice"], speed=request["speed"], lang=locale
        )
        if not 0 < len(samples) <= rate * 30 or not np.isfinite(samples).all():
            raise ValueError("invalid audio")
        pcm = (np.clip(samples, -1, 1) * 32767).astype("<i2")
        hop = rate // 25
        mouth = [
            round(min(1, 5 * float(np.sqrt(np.mean(samples[i:i + hop] ** 2)))), 4)
            for i in range(0, len(samples), hop)
        ]
        output = io.BytesIO()
        with wave.open(output, "wb") as wav:
            wav.setparams((1, 2, rate, 0, "NONE", "not compressed"))
            wav.writeframes(pcm.tobytes())
        print(json.dumps({
            "audio": base64.b64encode(output.getvalue()).decode("ascii"),
            "timeline": {"fps": rate / hop, "sentences": [{
                "text": request["text"], "start_s": 0, "duration_s": len(samples) / rate, "mouth": mouth
            }]},
        }), flush=True)
    except Exception:
        print(json.dumps({"error": "render_failed"}), flush=True)
