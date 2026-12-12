import argparse
import json
import resource
import subprocess
import time
from pathlib import Path

import numpy as np
import onnxruntime as ort
from kokoro_onnx import Kokoro
from phonemizer.backend import EspeakBackend

parser = argparse.ArgumentParser(description="Render DateWise's bilingual Kokoro comparison locally.")
parser.add_argument("--model", required=True, type=Path)
parser.add_argument("--voices", required=True, type=Path)
parser.add_argument("--out", required=True, type=Path)
args = parser.parse_args()
out = args.out
out.mkdir(parents=True, exist_ok=True)
options = ort.SessionOptions()
options.intra_op_num_threads = 2
options.inter_op_num_threads = 1
options.enable_profiling = False
clock = time.perf_counter()
session = ort.InferenceSession(str(args.model), sess_options=options, providers=['CPUExecutionProvider'])
voice_engine = Kokoro.from_session(session, str(args.voices))
cold_ms = round((time.perf_counter() - clock) * 1000)
available = EspeakBackend.supported_languages()
spanish = 'es-419' if 'es-419' in available else 'es'
print('Spanish phonemizer:', spanish, flush=True)

scripts = {
    'ava': ('af_bella', 0.92, 'You already have a good start. What caught your eye in their profile?',
            'Ya tienes un buen comienzo. ¿Qué te llamó la atención de su perfil?'),
    'ethan': ('am_michael', 0.94, 'Keep it simple. Coffee on Saturday sounds good. Does two work for you?',
              'Hazlo sencillo. Un café el sábado suena bien. ¿Te queda bien a las dos?'),
    'sofia': ('ef_dora', 0.92, 'I’m glad you tried. What’s one small step that feels right to you?',
              'Qué gusto que te animaste. ¿Cuál sería un paso pequeño que te haga sentir bien?'),
    'diego': ('em_alex', 0.91, 'It’s okay to want clarity. What do you want them to understand?',
              'Se vale querer claridad. ¿Qué quieres que la otra persona entienda?'),
}

stats = []
for coach, (voice, speed, english, espanol) in scripts.items():
    variants = [('en', 'en-us', english), ('es', spanish, espanol)]
    if spanish != 'es':
        variants.append(('es-baseline', 'es', espanol))
    for suffix, phonemizer_lang, script in variants:
        before = resource.getrusage(resource.RUSAGE_SELF)
        start = time.perf_counter()
        samples, rate, timings = voice_engine.create_timed(script, voice, speed=speed, lang=phonemizer_lang,
                                                           sentence_pause=0.25, clause_pause=0.10)
        milliseconds = round((time.perf_counter() - start) * 1000)
        after = resource.getrusage(resource.RUSAGE_SELF)
        cpu = (after.ru_utime + after.ru_stime) - (before.ru_utime + before.ru_stime)
        assert np.isfinite(samples).all() and len(samples) > rate and np.max(np.abs(samples)) > 0.01
        # Measure the same PCM samples that are encoded for playback.
        hop = rate // 25
        levels = [
            round(float(np.sqrt(np.mean(samples[index:index + hop] ** 2))), 5)
            for index in range(0, len(samples), hop)
        ]
        (out / f'{coach}-{suffix}.levels.json').write_text(
            json.dumps({'sample_rate': rate, 'hop_samples': hop, 'rms': levels})
        )
        target = out / f'{coach}-{suffix}.mp3'
        subprocess.run(['ffmpeg', '-loglevel', 'error', '-y', '-f', 'f32le', '-ar', str(rate), '-ac', '1',
                        '-i', 'pipe:0', '-b:a', '64k', str(target)],
                       input=samples.astype('<f4').tobytes(), check=True)
        row = {'coach': coach, 'sample': suffix, 'voice': voice, 'locale': phonemizer_lang, 'text': script,
               'render_ms': milliseconds, 'audio_s': round(len(samples) / rate, 2), 'cpu_s': round(cpu, 3),
               'phoneme_markers': len(timings), 'levels_25_hz': len(levels), 'peak': round(float(np.max(np.abs(samples))), 4)}
        stats.append(row)
        print(coach, suffix, milliseconds, 'ms', row['audio_s'], 's audio;', len(timings), 'markers', flush=True)
(out / 'metrics.json').write_text(json.dumps({'cold_model_load_ms': cold_ms, 'threads': 2,
                                             'outputs': [v.name for v in session.get_outputs()], 'samples': stats}, indent=2))
