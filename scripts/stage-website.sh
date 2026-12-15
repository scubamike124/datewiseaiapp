#!/usr/bin/env bash
# Assemble the marketing site locally from a root-based Flutter web build.
set -euo pipefail

if [[ $# != 2 ]]; then
  echo "Usage: $0 FLUTTER_WEB_BUILD NEW_OUTPUT_DIRECTORY" >&2
  exit 2
fi

repo_root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
build=$1
output=$2

if [[ ! -s "$build/flutter_bootstrap.js" ]] ||
  ! grep -Eq '<base href="/" */?>' "$build/index.html"; then
  echo "Build the Flutter web app with --base-href / before staging." >&2
  exit 2
fi

mkdir -- "$output"
cp -R -- "$build/." "$output/"
mv -- "$output/index.html" "$output/app.html"
cp -- "$repo_root/web/landing.html" "$output/index.html"
rm -f -- "$output/landing.html"
cp -R -- "$repo_root/web/fonts" "$repo_root/web/img" "$output/"
for page in privacy privacy-es terms terms-es support support-es; do
  cp -- "$repo_root/web/$page.html" "$output/"
done
cp -- "$repo_root/web/.htaccess" "$repo_root/web/_headers" "$repo_root/web/_redirects" "$output/"
sed -i 's@/index\.html       200@/app.html         200@' "$output/_redirects"
