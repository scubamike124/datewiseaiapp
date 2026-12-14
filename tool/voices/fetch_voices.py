#!/usr/bin/env python3
"""Fetch the natural coach voices into assets/voices/ so Flutter bundles them in the app (no download on the phone).

Source of truth: lib/services/neural_voice/neural_voices.dart (URL, SHA-256 and size of the Supertonic 3 pack and the
names of its files). The pack is checked against those pins; a mismatch stops the build.

  python3 tool/voices/fetch_voices.py                    # fetch (and verify) into assets/voices/
  python3 tool/voices/fetch_voices.py --cache DIR        # keep the downloaded archive in DIR between runs
  python3 tool/voices/fetch_voices.py --check-app APP    # after a build: the .app (or unpacked .xcarchive app) holds
                                                         # exactly these files; prints their sizes
Standard library only. Free: the archive comes from the k2-fsa/sherpa-onnx `tts-models` release.
"""
import argparse, hashlib, io, os, re, shutil, sys, tarfile, urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
CATALOG = os.path.join(ROOT, 'lib/services/neural_voice/neural_voices.dart')
OUT = os.path.join(ROOT, 'assets/voices')


def catalog():
    src = open(CATALOG, encoding='utf8').read()

    def const(name, pattern="'([^']+)'"):
        m = re.search(r"static const %s =\s*%s;" % (name, pattern), src)
        if not m:
            sys.exit(f'FAIL {CATALOG}: NeuralPack.{name} not found')
        return m.group(1)

    names = re.search(r"static const files = \[([^\]]+)\];", src).group(1).replace(' ', '').split(',')
    files = [const(n) for n in names if n]
    if len(files) != 7:
        sys.exit(f'expected the 7 model files in {CATALOG}, found {files}')
    return dict(folder=const('folder'), url=const('archiveUrl'), sha=const('archiveSha256', "'([0-9a-f]{64})'"),
                size=int(const('archiveBytes', r"(\d+)")), files=files)


def get(url, size, sha, cache):
    key = os.path.join(cache, sha) if cache else None
    if key and os.path.exists(key):
        data = open(key, 'rb').read()
    else:
        with urllib.request.urlopen(url, timeout=300) as r:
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
    pack = catalog()
    data = get(pack['url'], pack['size'], pack['sha'], cache)
    dest = os.path.join(OUT, pack['folder'])
    os.makedirs(dest, exist_ok=True)
    found = set()
    with tarfile.open(fileobj=io.BytesIO(data), mode='r:bz2') as tf:
        for m in tf:
            if not m.isfile():
                continue
            parts = m.name.split('/')
            if m.name.startswith('/') or '..' in parts:
                sys.exit(f'FAIL unsafe path in the pack: {m.name}')
            if len(parts) == 2 and parts[1] in pack['files']:
                with open(os.path.join(dest, parts[1]), 'wb') as f:
                    shutil.copyfileobj(tf.extractfile(m), f)
                found.add(parts[1])
    if found != set(pack['files']):
        sys.exit(f'FAIL the pack lacks {sorted(set(pack["files"]) - found)}')
    total = sum(os.path.getsize(os.path.join(dest, f)) for f in pack['files'])
    print(f'ok {pack["folder"]}: {len(found)} files, {total / 1e6:.1f} MB')


def sha(path):
    h = hashlib.sha256()
    with open(path, 'rb') as f:
        for b in iter(lambda: f.read(1 << 20), b''):
            h.update(b)
    return h.hexdigest()


def check_app(app):
    pack = catalog()
    base = os.path.join(app, 'Frameworks/App.framework/flutter_assets/assets/voices')
    total = 0
    for name in pack['files']:
        rel = f'{pack["folder"]}/{name}'
        src, got = os.path.join(OUT, rel), os.path.join(base, rel)
        if not os.path.isfile(got) or os.path.getsize(got) == 0:
            sys.exit(f'FAIL the app does not contain {rel} (looked in {base})')
        if not os.path.isfile(src) or sha(src) != sha(got):
            sys.exit(f'FAIL {rel} in the app differs from the fetched, verified file')
        total += os.path.getsize(got)
        print(f'bundled {rel}: {os.path.getsize(got)} bytes')
    print(f'natural voices in the app: {total / 1e6:.1f} MB (one model, four coach voices)')


if __name__ == '__main__':
    ap = argparse.ArgumentParser()
    ap.add_argument('--cache')
    ap.add_argument('--check-app')
    a = ap.parse_args()
    check_app(a.check_app) if a.check_app else fetch(a.cache)
