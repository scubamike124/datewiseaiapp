"""Check the owner-accepted Supertonic 3 source and the actual bundled voice directory."""
import hashlib
import json
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[2]

def verify(folder, expected):
    for name, digest in expected.items():
        f = folder / name
        if f.is_symlink() or not f.is_file() or hashlib.sha256(f.read_bytes()).hexdigest() != digest:
            raise ValueError(f'Unapproved or missing release file: {name}')

def check(voices=None, root=ROOT):
    pins = json.loads((ROOT / 'tool/voices/accepted_55405.json').read_text())
    verify(root, pins['source'])
    if voices is not None:
        paths = list(voices.rglob('*'))
        actual = {p.relative_to(voices).as_posix() for p in paths if p.is_file()}
        actual.discard('supertonic-3/.gitkeep')
        if voices.is_symlink() or any(p.is_symlink() for p in paths) or actual != set(pins['model']):
            raise ValueError('Voice asset list differs from build 55405')
        verify(voices, pins['model'])

if __name__ == '__main__':
    if len(sys.argv) > 2:
        sys.exit('Expected at most one archived voices directory')
    check(Path(sys.argv[1]) if len(sys.argv) == 2 else None)
    print('Accepted Supertonic 3 pins verified' + (' including archived files' if len(sys.argv)==2 else ' (source only)'))
