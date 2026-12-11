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
  MAESTRO_CLI_NO_ANALYTICS=true maestro --device "$sim" test \
    --format junit --output "$out/$locale/junit.xml" \
    --test-output-dir "$out/$locale" "$@" .maestro/ios-navigation.yaml
}

run_flow en \
  -e LANGUAGE=English -e 'LANGUAGE_TITLE=Choose your language' \
  -e CONTINUE=Continue -e 'AGE_TITLE=DateWise is for adults\.' \
  -e 'AGE_CONFIRM=I am 18 or older' -e 'COACH_TITLE=Choose your dating coach' \
  -e 'CHOOSE_COACH=Chat with Ava' -e 'RESTORE=Restore purchases' \
  -e 'SUBSCRIBE=Subscribe for .+' -e COACH_NAME=Ava \
  -e 'HOME_TAB=Home tab' -e 'COACHES_TAB=Coaches tab' -e 'CHAT_TAB=Chat tab' \
  -e 'PROGRESS_TAB=Progress tab' -e 'YOU_TAB=You tab' -e 'PLAN=Your plan this week' \
  -e 'CHAT_PROMPT=Write to Ava.*' -e PROGRESS_TITLE=Progress -e LANGUAGE_ROW=Language
run_flow es \
  -e LANGUAGE=Español -e 'LANGUAGE_TITLE=Elige tu idioma' \
  -e CONTINUE=Continuar -e 'AGE_TITLE=DateWise es solo para adultos\.' \
  -e 'AGE_CONFIRM=Tengo 18 años o más' -e 'COACH_TITLE=Elige a tu coach de citas' \
  -e 'CHOOSE_COACH=Chatear con Sofía' -e 'RESTORE=Restaurar compras' \
  -e 'SUBSCRIBE=Suscribirme por .+' -e COACH_NAME=Sofía \
  -e 'HOME_TAB=Pestaña Inicio' -e 'COACHES_TAB=Pestaña Coaches' -e 'CHAT_TAB=Pestaña Chat' \
  -e 'PROGRESS_TAB=Pestaña Progreso' -e 'YOU_TAB=Pestaña Tú' -e 'PLAN=Tu plan de esta semana' \
  -e 'CHAT_PROMPT=Escríbele a Sofía.*' -e PROGRESS_TITLE=Progreso -e LANGUAGE_ROW=Idioma
