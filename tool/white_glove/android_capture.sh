#!/usr/bin/env bash
# Dedicated disposable Android emulator, never an owner device.
set -euo pipefail
app=${1:?application ID}
out=${2:?empty output directory}
[[ "$app" =~ ^[a-zA-Z][a-zA-Z0-9_.]+$ ]]
[[ "$(adb shell getprop ro.kernel.qemu | tr -d '\r')" = 1 ]]
mkdir "$out"
trap 'adb shell wm size reset; adb shell wm density reset' EXIT
failed=0
for shape in phone:1080x1920:420 seven:1200x1920:280 ten:1600x2560:260; do
  IFS=: read -r family size density <<< "$shape"
  adb shell wm size "$size"
  adb shell wm density "$density"
  sleep 3
  for lang in en es; do
    prefix="$family-$lang"
    ok=0
    for attempt in 1 2; do
      echo "Testing $prefix, attempt $attempt"
      adb shell pm clear "$app" | grep Success
      adb shell run-as "$app" mkdir -p files
      if [[ "$lang" = es ]]; then adb shell run-as "$app" touch files/wg-es; fi
      adb logcat -c
      if ! timeout 430 adb shell am instrument -w -r "$app.test/androidx.test.runner.AndroidJUnitRunner" > "$RUNNER_TEMP/result"; then
        adb shell am force-stop "$app"
        continue
      fi
      tail -18 "$RUNNER_TEMP/result" | cut -c1-260
      if ! grep -Eq 'OK \([1-9][0-9]* tests?\)' "$RUNNER_TEMP/result"; then
        adb logcat -d -s flutter:E AndroidRuntime:E | tail -22 |cut -c1-180
        continue
      fi
      if adb logcat -b crash -d |grep -F "Process: $app,"; then continue; fi
      if adb shell dumpsys package "$app" | grep -q 'android.permission.RECORD_AUDIO: granted=true'; then exit 1; fi
      valid=1
      for tab in home coaches progress you; do
        file="$out/$prefix-$tab.png"
        adb exec-out run-as "$app" cat "files/$tab.png" > "$file" || valid=0
        python3 - "$file" "$size" <<'PY' || valid=0
from PIL import Image, ImageStat
import sys
with Image.open(sys.argv[1]) as im:
    assert im.format=='PNG' and im.size==tuple(map(int,sys.argv[2].split('x')))
    assert max(ImageStat.Stat(im.convert('RGB').resize((64,64))).stddev)>4
PY
      done
      if ((valid)); then ok=1; break; fi
    done
    if ((!ok)); then failed=1; fi
  done
done
if ((failed)); then exit 1; fi
python3 - "$out" <<'PY'
import hashlib,json,os,sys
from pathlib import Path
p=Path(sys.argv[1])
files={f.name:hashlib.sha256(f.read_bytes()).hexdigest() for f in p.glob('*.png')}
assert len(files)==len(set(files.values()))==24
(p/'capture-meta.json').write_text(json.dumps(dict(commit=os.environ['GITHUB_SHA'],build=os.environ['GITHUB_RUN_ID'],files=files)))
PY
