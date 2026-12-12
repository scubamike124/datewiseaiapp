"""Verify real WAV playback and jaw timing on an isolated Kokoro service."""
import io
import json
import math
import os
import statistics
import struct
import sys
import time
import urllib.error
import urllib.request
from urllib.parse import urlsplit
import wave

base = sys.argv[1].rstrip("/")
origin = urlsplit(base)
if (not origin.hostname or origin.username or origin.password or origin.path
        or origin.query or origin.fragment
        or (origin.scheme != "https" and (origin.scheme, origin.hostname) != ("http", "127.0.0.1"))):
    sys.exit("Use the verified HTTPS service origin or an HTTP loopback origin.")
token = os.environ["KOKORO_TEST_ENTITLEMENT"]


class NoRedirects(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


http = urllib.request.build_opener(NoRedirects())

def post(data, authorized=True):
    headers = {"Content-Type": "application/json"}
    if authorized:
        headers["X-DateWise-Entitlement"] = token
    request = urllib.request.Request(base + "/v1/speech", json.dumps(data).encode(), headers)
    try:
        with http.open(request, timeout=7) as response:
            return response.status, json.load(response)
    except urllib.error.HTTPError as error:
        return error.code, json.load(error)

latencies = []
for voice in ["af_bella", "am_michael", "ef_dora", "em_alex"]:
    for locale, text in [
        ("en-us", "What caught your eye? Here’s one thing you can try."),
        ("es", "¿Qué te llamó la atención? Aquí tienes una idea."),
    ]:
        request = dict(voice=voice, lang=locale, text=text, speed=.92)
        if not latencies:
            assert post(request, False)[0] == 403
        clock = time.monotonic()
        code, data = post(request)
        elapsed = round((time.monotonic() - clock) * 1000)
        assert code == 200, (code, data)
        clip_path = data["audio_url"]
        assert clip_path.startswith("/clips/")
        url = base + clip_path
        with http.open(url, timeout=7) as response:
            audio = response.read()
        with http.open(urllib.request.Request(url, headers={"Range": "bytes=0-43"}), timeout=7) as response:
            assert response.status == 206 and len(response.read()) == 44
        with wave.open(io.BytesIO(audio)) as clip:
            pcm = struct.unpack("<" + "h" * clip.getnframes(), clip.readframes(clip.getnframes()))
            rate = clip.getframerate()
        segment = data["timeline"]["sentences"][0]
        fps = data["timeline"]["fps"]
        assert abs(len(pcm) / rate - segment["duration_s"]) < 1 / rate
        assert abs(len(segment["mouth"]) / fps - segment["duration_s"]) < 1 / fps
        hop = round(rate / fps)
        for i, level in enumerate(segment["mouth"]):
            frame = pcm[i * hop:(i + 1) * hop]
            rms = math.sqrt(sum((sample / 32767) ** 2 for sample in frame) / len(frame))
            assert abs(level - min(1, 5 * rms)) < .001
        assert max(segment["mouth"]) > .05
        latencies.append(elapsed)
        print(voice, locale, elapsed, "ms", round(segment["duration_s"], 2), "seconds")

if "--check-budget" in sys.argv[2:]:
    assert base.startswith("http://127.0.0.1:"), "budget check requires a disposable loopback service"
    assert post(dict(voice="af_bella", lang="en-us", text="a " * 500, speed=.92))[0] == 429
print("Eight clips passed. Median render request:", statistics.median(latencies), "ms")
