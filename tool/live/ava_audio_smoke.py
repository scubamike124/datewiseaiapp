"""Two bounded, authenticated Ava conversations and their Kokoro clips."""
import base64
import io
import json
import os
import re
import sys
import time
import urllib.error
import urllib.request
import wave

COACH = "https://datewise-coach-staging.scubamike124.workers.dev"
SPEECH = "https://datewise-kokoro-trial-staging.up.railway.app"


class NoRedirects(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


opener = urllib.request.build_opener(NoRedirects())


def request(url, stage, *, payload=None, token=None, range_header=None):
    headers = {}
    if payload is not None:
        headers["Content-Type"] = "application/json"
    if token:
        headers["X-DateWise-Entitlement"] = token
    if range_header:
        headers["Range"] = range_header
    data = json.dumps(payload).encode() if payload is not None else None
    try:
        return opener.open(urllib.request.Request(url, data=data, headers=headers), timeout=15)
    except urllib.error.HTTPError as error:
        code = None
        try:
            code = json.loads(error.read(8192)).get("code")
        except (ValueError, AttributeError):
            pass
        suffix = " " + code if isinstance(code, str) and re.fullmatch(r"[A-Z_]{2,50}", code) else ""
        raise RuntimeError(f"{stage} returned HTTP {error.code}{suffix}") from None


def run(token):
    with request(COACH + "/?version", "staging budget preflight") as response:
        deployed = json.load(response)
    limits = deployed.get("limits") or {}
    if (deployed.get("version") != "chat-v7-cost-guard" or limits.get("dailyNeurons") != 1000
            or limits.get("sandboxNeurons") != 1000 or limits.get("boundedStagingQa") is not True
            or limits.get("maxInputTokens") != 4000 or limits.get("maxOutputTokens") != 300):
        raise RuntimeError("Staging quota verification failed before any inference")

    for number, opener in enumerate((
        "I met Sam at a bookshop. Give me one short, friendly opening text.",
        "I met Alex on a hiking trail. Give me one short, friendly opening text.",
    ), start=1):
        conversation(token, number, opener)
    print("Physical iPhone audio-session and audible playback require device evidence.")


def conversation(token, number, opener):
    label = f"Ava conversation {number}"
    history = []
    for turn, prompt in enumerate((
        opener,
        "Make that text a bit more playful. Answer with one short sentence.",
    ), start=1):
        history.append(dict(role="user", content=prompt))
        started = time.monotonic()
        pieces = []
        done = False
        with request(COACH + "/", f"{label} turn {turn}", token=token,
                     payload=dict(tier="premium", coachId="ava", messages=history)) as reply:
            if reply.headers.get_content_type() != "text/event-stream":
                raise RuntimeError("Ava did not return a speech-ready event stream")
            for line in reply:
                if not line.startswith(b"data:"):
                    continue
                data = line[5:].strip()
                if data == b"[DONE]":
                    done = True
                    break
                event = json.loads(data)
                if "error" in event:
                    raise RuntimeError(f"{label} turn {turn} returned an inference stream error")
                if isinstance(event.get("response"), str):
                    pieces.append(event["response"])
                else:
                    choices = event.get("choices") or []
                    if choices:
                        content = (choices[0].get("delta") or {}).get("content")
                        if isinstance(content, str):
                            pieces.append(content)
        text = "".join(pieces).strip()
        if not done or not text:
            raise RuntimeError(f"{label} turn {turn} did not return a complete reply")
        history.append(dict(role="assistant", content=text))
        print(f"{label} turn {turn}: authenticated coaching stream complete in {time.monotonic() - started:.2f}s")

    # Match the iPhone flow: one short speech chunk from the completed reply.
    body = re.split(r"\n\s*OPTIONS\s*:", text, maxsplit=1, flags=re.I)[0].strip()
    chunk = re.split(r"(?<=[.!?])\s+", body, maxsplit=1)[0]
    if not 0 < len(chunk) <= 150:
        raise RuntimeError("Ava reply did not contain the requested short spoken sentence")
    started = time.monotonic()
    with request(SPEECH + "/v1/speech", f"{label} Kokoro render", token=token,
                 payload=dict(text=chunk, voice="af_bella", lang="en-us", speed=.855)) as response:
        clip = json.load(response)
    render_elapsed = time.monotonic() - started
    path = clip.get("audio_url", "")
    if not re.fullmatch(r"/clips/[a-f0-9]+\.wav", path):
        raise RuntimeError("Kokoro clip did not use the isolated service origin")
    with request(SPEECH + path, "Ava WAV delivery", range_header="bytes=0-43") as response:
        if response.status != 206 or not response.read(45).startswith(b"RIFF"):
            raise RuntimeError("Kokoro WAV playback range failed")
    with request(SPEECH + path, "Ava WAV decode") as response:
        with wave.open(io.BytesIO(response.read(2_000_000)), "rb") as wav:
            rate, frames = wav.getframerate(), wav.getnframes()
            pcm = wav.readframes(frames)
    mouth = clip["timeline"]["sentences"][0]["mouth"]
    fps = clip["timeline"]["fps"]
    if not pcm or not any(pcm) or not mouth or max(mouth) <= 0 or abs(len(mouth) / fps - frames / rate) > 1 / fps:
        raise RuntimeError("Kokoro returned silent audio or mismatched mouth timing")
    print(f"{label} Kokoro: authenticated WAV and range delivery verified, {render_elapsed:.2f}s render round-trip")


if __name__ == "__main__":
    try:
        if os.environ.get("AVA_HEADROOM_VERIFIED") != "true":
            raise RuntimeError("DateWise staging and shared-account quota headroom must be verified before live inference")
        entitlement = os.environ.get("DW_TEST_JWS")
        if not entitlement:
            raise RuntimeError("The existing DW_TEST_JWS Actions secret is unavailable")
        payload = entitlement.split(".")[1]
        claims = json.loads(base64.urlsafe_b64decode(payload + "=" * (-len(payload) % 4)))
        if (claims.get("environment") != "Sandbox" or claims.get("bundleId") != "com.datewise.datewiseAi"
                or claims.get("productId") != "datewise_premium_monthly"
                or int(claims.get("expiresDate", 0)) <= time.time() * 1000):
            raise RuntimeError("The Actions entitlement must be a fresh DateWise Sandbox subscription")
        run(entitlement)
    except RuntimeError as error:
        print("::error title=Ava pipeline::" + str(error))
        sys.exit(1)
    except Exception as error:
        sys.exit(f"Pipeline check stopped ({type(error).__name__})")
