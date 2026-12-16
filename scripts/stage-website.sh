#!/usr/bin/env bash
# Assemble the marketing site locally from a root-based Flutter web build.
set -euo pipefail

if [[ $# != 2 ]]; then
  echo "Usage: $0 FLUTTER_WEB_BUILD|--support-only NEW_OUTPUT_DIRECTORY" >&2
  exit 2
fi

repo_root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
build=$1
output=$2

if [[ "$build" != --support-only ]]; then
  if [[ ! -s "$build/flutter_bootstrap.js" ]] ||
    ! grep -Eq '<base href="/" */?>' "$build/index.html"; then
    echo "Build the Flutter web app with --base-href / before staging." >&2
    exit 2
  fi

  # Do not mistake a stale marketing website or partial bundle for DateWise v2.
  # Flutter version.json includes the app's semantic version (the build number
  # may legitimately vary by CI). All eight original coach portraits must exist.
  node --input-type=module - "$repo_root/pubspec.yaml" "$build" <<'JS'
import fs from "node:fs";
import path from "node:path";
const [pubspec, build] = process.argv.slice(2);
const expected = /^version:\s*([^+\s]+)(?:\+[^\s]+)?\s*$/m.exec(fs.readFileSync(pubspec, "utf8"))?.[1];
if (!expected) throw Error("Cannot determine DateWise source version.");
const version = JSON.parse(fs.readFileSync(path.join(build, "version.json"), "utf8"));
if (version.version !== expected) {
  throw Error(`Stale DateWise web build: expected ${expected}, got ${version.version ?? "missing"}.`);
}
for (const coach of ["ava", "ethan", "sofia", "diego"]) {
  for (const portrait of ["hero", "avatar"]) {
    const file = path.join(build, "assets", "assets", "coaches", `${coach}-${portrait}.jpg`);
    if (!fs.statSync(file, { throwIfNoEntry: false })?.size) throw Error(`Missing coach portrait: ${file}`);
  }
}
if (!fs.statSync(path.join(build, "main.dart.js"), { throwIfNoEntry: false })?.size) {
  throw Error("Missing compiled Flutter application: main.dart.js.");
}
JS

  mkdir -- "$output"
  cp -R -- "$build/." "$output/"
  mv -- "$output/index.html" "$output/app.html"
  cp -- "$repo_root/web/landing.html" "$output/index.html"
  rm -f -- "$output/landing.html"
else
  mkdir -- "$output"
fi
cp -R -- "$repo_root/web/fonts" "$repo_root/web/img" "$output/"
for page in privacy privacy-es terms terms-es support support-es; do
  cp -- "$repo_root/web/$page.html" "$output/"
done
sed -i 's@href="https://datewise-legal.lovable.app/@href="/@g' \
  "$output/support.html" "$output/support-es.html"
if [[ "$build" == --support-only ]]; then
  cp -- "$output/support.html" "$output/index.html"
fi
mkdir -p -- "$output/es"
cp -- "$output/support-es.html" "$output/es/support.html"
cp -- "$repo_root/web/.htaccess" "$repo_root/web/_headers" "$repo_root/web/_redirects" "$output/"
sed -i 's@/index\.html       200@/app.html         200@' "$output/_redirects"
