#!/usr/bin/env bash
# Assemble a Pages candidate from the current publicly served DateWise web build.
# The original iPhone build is independent of these files.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
if [[ $# != 1 || -e "$1" ]]; then
  echo "Usage: $0 NEW_OUTPUT_DIRECTORY" >&2
  exit 2
fi
destination=$1
fixture=$(mktemp -d)
trap 'rm -rf -- "$fixture"' EXIT
origin=https://datewiseai.com
read_live() {
  mkdir -p -- "$fixture/$(dirname "$1")"
  curl --proto '=https' -fsS --max-time 25 "$origin/$1" -o "$fixture/$1"
}
# Asset paths are the two entries in the live Flutter AssetManifest and two
# entries in FontManifest. Recheck both manifests before using this inventory.
for file in flutter_bootstrap.js flutter_service_worker.js main.dart.js version.json manifest.json \
  assets/AssetManifest.bin assets/AssetManifest.bin.json assets/FontManifest.json assets/NOTICES \
  assets/images/hero.jpg assets/fonts/MaterialIcons-Regular.otf \
  assets/packages/cupertino_icons/assets/CupertinoIcons.ttf; do
  read_live "$file"
done
node --input-type=module - "$fixture" <<'JS'
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
const root = process.argv[2];
const manifest = Buffer.from(JSON.parse(readFileSync(root + "/assets/AssetManifest.bin.json", "utf8")), "base64");
assert(manifest.equals(readFileSync(root + "/assets/AssetManifest.bin")));
assert.equal(manifest[0], 13);
assert.equal(manifest[1], 2);
for (const name of ["images/hero.jpg", "packages/cupertino_icons/assets/CupertinoIcons.ttf"]) assert(manifest.includes(name));
const fonts = JSON.parse(readFileSync(root + "/assets/FontManifest.json", "utf8"));
assert.deepEqual(fonts.flatMap((family) => family.fonts.map((font) => font.asset)).sort(),
  ["fonts/MaterialIcons-Regular.otf", "packages/cupertino_icons/assets/CupertinoIcons.ttf"]);
assert(readFileSync(root + "/flutter_bootstrap.js", "utf8").includes('"mainJsPath":"main.dart.js"'));
JS
# Use the tracked Flutter shell. The GoDaddy-served HTML includes its
# host-injected analytics snippet, which is unnecessary on Cloudflare.
cp web/index.html "$fixture/index.html"
sed -i 's@\$FLUTTER_BASE_HREF@/@' "$fixture/index.html"
cp web/favicon.png "$fixture/"
cp -R web/icons "$fixture/"
scripts/stage-website.sh "$fixture" "$destination"
# Pages canonicalizes .html paths to clean URLs. Real files provide the two
# legal aliases without a rewrite loop. Existing /privacy and /terms aliases
# are served by the original files.
cp "$destination/privacy.html" "$destination/privacy-policy.html"
cp "$destination/terms.html" "$destination/terms-of-service.html"
rm -f -- "$destination/.htaccess" "$destination/_redirects"
# Keep every preview URL out of indexing. Remove this directive from a
# separately staged production artifact only after DNS cutover approval.
sed -i '0,/^\/\*/s//\/*\n  X-Robots-Tag: noindex, nofollow/' "$destination/_headers"
