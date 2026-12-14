#!/usr/bin/env python3
"""Fetch the natural coach voices into assets/voices/ so Flutter bundles them in the app (no download on the phone).

Source of truth: lib/services/neural_voice/neural_voices.dart (URL, SHA-256 and size of each pack and of the English
word list, and the words added to it). Every file is checked against those pins; a mismatch stops the build.

  python3 tool/voices/fetch_voices.py                    # fetch (and verify) into assets/voices/
  python3 tool/voices/fetch_voices.py --cache DIR        # keep the downloaded archives in DIR between runs
  python3 tool/voices/fetch_voices.py --check-app APP    # after a build: the .app (or unpacked .xcarchive app) holds
                                                         # exactly these files; prints their sizes
Standard library only. Free: the archives come from the k2-fsa/sherpa-onnx `tts-models` release.
"""
import argparse, bz2, hashlib, io, os, re, shutil, sys, tarfile, urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
CATALOG = os.path.join(ROOT, 'lib/services/neural_voice/neural_voices.dart')
OUT = os.path.join(ROOT, 'assets/voices')
KEEP = {'tokens.txt': 'tokens.txt', 'MODEL_CARD': 'MODEL_CARD'}  # plus <name>.onnx -> model.onnx


def catalog():
    src = open(CATALOG, encoding='utf8').read()
    release = re.search(r"_release = '([^']+)'", src).group(1)
    packs = {}
    for m in re.finditer(r"archiveUrl: '([^']+)',\s*archiveSha256: '([0-9a-f]{64})',\s*archiveBytes: (\d+),\s*modelName: '([^']+)'", src):
        url = m.group(1).replace('$_release', release)
        name = m.group(4)[:-len('.onnx')]
        packs[name] = dict(url=url, sha=m.group(2), size=int(m.group(3)), model=m.group(4))
    lm = re.search(r"englishLexicon = NeuralDownload\(\s*url: '([^']+)',\s*sha256: '([0-9a-f]{64})',\s*bytes: (\d+),\s*fileName: '([^']+)'", src)
    lexicon = dict(url=lm.group(1).replace('$_release', release), sha=lm.group(2), size=int(lm.group(3)), file=lm.group(4))
    supp = re.search(r"englishLexiconSupplement = '''\n(.*?)'''", src, re.S).group(1)
    if len(packs) != 3 or not packs:
        sys.exit(f'expected 3 distinct voice packs in {CATALOG}, found {sorted(packs)}')
    return packs, lexicon, supp


def get(url, size, sha, cache):
    key = os.path.join(cache, sha) if cache else None
    if key and os.path.exists(key):
        data = open(key, 'rb').read()
    else:
        with urllib.request.urlopen(url, timeout=120) as r:
            data = r.read()
        if key:
            os.makedirs(cache, exist_ok=True)
            open(key, 'wb').write(data)
    if len(data) != size:
        sys.exit(f'FAIL {url}: {len(data)} bytes, pinned {size}')
    if hashlib.sha256(data).hexdigest() != sha:
        sys.exit(f'FAIL {url}: SHA-256 does not match the pin in neural_voices.dart')
    return data


def fetch(cache):
    packs, lexicon, supp = catalog()
    for name, p in packs.items():
        data = get(p['url'], p['size'], p['sha'], cache)
        dest = os.path.join(OUT, name)
        os.makedirs(dest, exist_ok=True)
        want = dict(KEEP)
        want[p['model']] = 'model.onnx'
        found = set()
        with tarfile.open(fileobj=io.BytesIO(data), mode='r:bz2') as tf:
            for m in tf:
                if not m.isfile():
                    continue
                parts = m.name.split('/')
                if m.name.startswith('/') or '..' in parts:
                    sys.exit(f'FAIL {name}: unsafe path {m.name}')
                if len(parts) == 2 and parts[1] in want:
                    with open(os.path.join(dest, want[parts[1]]), 'wb') as f:
                        shutil.copyfileobj(tf.extractfile(m), f)
                    found.add(parts[1])
        if found != set(want):
            sys.exit(f'FAIL {name}: pack lacks {sorted(set(want) - found)}')
        print(f'ok {name}: model {os.path.getsize(os.path.join(dest, "model.onnx"))} bytes')
    lex = get(lexicon['url'], lexicon['size'], lexicon['sha'], cache)
    os.makedirs(os.path.join(OUT, 'lexicon'), exist_ok=True)
    with open(os.path.join(OUT, 'lexicon', lexicon['file']), 'wb') as f:
        f.write(lex)  # the pinned checksum covers the file as published; the added words follow it
        f.write(supp.encode('utf8'))
    print(f'ok lexicon: {lexicon["file"]} (+ {len(supp.splitlines())} added words)')


def sha(path):
    h = hashlib.sha256()
    with open(path, 'rb') as f:
        for b in iter(lambda: f.read(1 << 20), b''):
            h.update(b)
    return h.hexdigest()


def check_app(app):
    packs, lexicon, _ = catalog()
    base = os.path.join(app, 'Frameworks/App.framework/flutter_assets/assets/voices')
    files = [f'{n}/{f}' for n in packs for f in ('model.onnx', 'tokens.txt')] + [f'lexicon/{lexicon["file"]}']
    total = 0
    for rel in files:
        src, got = os.path.join(OUT, rel), os.path.join(base, rel)
        if not os.path.isfile(got) or os.path.getsize(got) == 0:
            sys.exit(f'FAIL the app does not contain {rel} (looked in {base})')
        if not os.path.isfile(src) or sha(src) != sha(got):
            sys.exit(f'FAIL {rel} in the app differs from the fetched, verified file')
        total += os.path.getsize(got)
        print(f'bundled {rel}: {os.path.getsize(got)} bytes')
    print(f'natural voices in the app: {total / 1e6:.1f} MB ({len(packs)} models, one shared English pack)')


if __name__ == '__main__':
    ap = argparse.ArgumentParser()
    ap.add_argument('--cache')
    ap.add_argument('--check-app')
    a = ap.parse_args()
    check_app(a.check_app) if a.check_app else fetch(a.cache)
