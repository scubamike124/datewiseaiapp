#!/usr/bin/env bash
set -euo pipefail

if [[ $# != 1 ]]; then
  echo "Usage: $0 <booted iPhone simulator UDID>" >&2
  exit 2
fi

sim="$1"
repo="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$repo"
out="$repo/build/maestro-ios"
mkdir -p "$out"

# The two defines are available only in debug native binaries. This app
# never reaches the coach API or makes an App Store purchase.
flutter build ios --simulator --debug \
  --dart-define=DW_MOCK_AI=true --dart-define=DW_FAKE_STORE=true
xcrun simctl install "$sim" build/ios/iphonesimulator/Runner.app

run_flow() {
  local locale="$1"
  shift
  mkdir -p "$out/$locale"
  if ! MAESTRO_CLI_NO_ANALYTICS=true maestro --device "$sim" test \
    --format junit --output "$out/$locale/junit.xml" \
    --test-output-dir "$out/$locale" "$@" .maestro/ios-navigation.yaml 2>&1 \
    | tee "$out/$locale/maestro.log"; then
    if [[ ${GITHUB_ACTIONS:-} == true ]]; then
      python3 - "$out/$locale" <<'PYTHON'
import pathlib
import re
import sys
import xml.etree.ElementTree as ET

result = pathlib.Path(sys.argv[1])
report = result / "junit.xml"
errors = []
if report.exists():
    for case in ET.parse(report).iter("testcase"):
        for failure in case.findall("failure") + case.findall("error"):
            errors.append(f"{case.get('name')}: {failure.get('message') or failure.text or 'Failed'}")
if not errors:
    output = (result / "maestro.log").read_text(errors="replace")
    errors.append(re.sub(r"\x1b\[[0-9;]*m", "", output)[-900:])
for error in errors:
    escaped = error[:1200].replace("%", "%25").replace("\r", "%0D").replace("\n", "%0A")
    print(f"::error title=Maestro ({result.name})::{escaped}")
PYTHON
    fi
    return 1
  fi
}

run_flow en \
  -e LANGUAGE=English -e 'LANGUAGE_TITLE=Choose your language' \
  -e CONTINUE=Continue -e 'AGE_TITLE=DateWise is for adults\.' \
  -e 'AGE_CONFIRM=I am 18 or older' -e 'COACH_TITLE=Choose your dating coach' \
  -e 'CHOOSE_COACH=Chat with Ava' -e 'RESTORE=Restore purchases' \
  -e 'SUBSCRIBE=Subscribe for .+' -e COACH_NAME=Ava \
  -e 'HOME_TAB=Home tab' -e 'COACHES_TAB=Coaches tab' -e 'CHAT_TAB=Chat tab' \
  -e 'PROGRESS_TAB=Progress tab' -e 'YOU_TAB=You tab' -e 'PLAN=YOUR PLAN THIS WEEK' \
  -e 'CHAT_PROMPT=Message Ava.*' -e PROGRESS_TITLE=Progress -e LANGUAGE_ROW=Language
run_flow es \
  -e LANGUAGE=Español -e 'LANGUAGE_TITLE=Elige tu idioma' \
  -e CONTINUE=Continuar -e 'AGE_TITLE=DateWise es solo para adultos\.' \
  -e 'AGE_CONFIRM=Tengo 18 años o más' -e 'COACH_TITLE=Elige a tu coach de citas' \
  -e 'CHOOSE_COACH=Chatear con Sofía' -e 'RESTORE=Restaurar compras' \
  -e 'SUBSCRIBE=Suscribirme por .+' -e COACH_NAME=Sofía \
  -e 'HOME_TAB=Pestaña Inicio' -e 'COACHES_TAB=Pestaña Coaches' -e 'CHAT_TAB=Pestaña Chat' \
  -e 'PROGRESS_TAB=Pestaña Progreso' -e 'YOU_TAB=Pestaña Tú' -e 'PLAN=TU PLAN DE ESTA SEMANA' \
  -e 'CHAT_PROMPT=Escríbele a Sofía.*' -e PROGRESS_TITLE=Progreso -e LANGUAGE_ROW=Idioma
