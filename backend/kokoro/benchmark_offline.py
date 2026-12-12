"""Measure the bilingual Sherpa-ONNX candidate on the current machine."""
import argparse
from pathlib import Path
import statistics
from time import perf_counter

import numpy as np
import sherpa_onnx

VOICES = {
    2: "af_bella",
    16: "am_michael",
    28: "ef_dora",
    29: "em_alex",
}
SAMPLES = {
    "en-us": "What caught your eye? Here’s one thing you can try.",
    "es-419": "¿Qué te llamó la atención? Aquí tienes una idea.",
}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("model_dir", type=Path)
    directory = parser.parse_args().model_dir
    latencies = []
    distinct = set()
    for language, text in SAMPLES.items():
        start = perf_counter()
        model = sherpa_onnx.OfflineTtsKokoroModelConfig(
            model=str(directory / "model.int8.onnx"),
            voices=str(directory / "voices.bin"),
            tokens=str(directory / "tokens.txt"),
            data_dir=str(directory / "espeak-ng-data"),
            lang=language,
        )
        config = sherpa_onnx.OfflineTtsModelConfig(
            kokoro=model, num_threads=2, provider="cpu"
        )
        engine = sherpa_onnx.OfflineTts(sherpa_onnx.OfflineTtsConfig(model=config))
        print(f"{language} loaded in {1000 * (perf_counter() - start):.0f} ms", flush=True)
        for speaker, voice in VOICES.items():
            start = perf_counter()
            clip = engine.generate(text, sid=speaker, speed=0.92)
            elapsed = round(1000 * (perf_counter() - start))
            samples = np.asarray(clip.samples, dtype=np.float32)
            if (clip.sample_rate != 24000 or len(samples) <= 24000
                    or not np.isfinite(samples).all() or np.max(np.abs(samples)) <= 0.05):
                raise RuntimeError(f"Invalid audio for {voice} ({language})")
            distinct.add(samples.tobytes())
            latencies.append(elapsed)
            print(f"{voice} {language} {elapsed} ms, {len(samples) / clip.sample_rate:.2f} s", flush=True)
        del engine
    if len(distinct) != len(latencies):
        raise RuntimeError("Duplicate audio across coach or language")
    print(f"{len(latencies)} clips, median {statistics.median(latencies):.0f} ms")


if __name__ == "__main__":
    main()
