#!/usr/bin/env bash
# Stage a newly built DateWise web app. Never copy a deployed site's old bundle.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
if [[ $# != 2 || -e "$2" ]]; then
  echo "Usage: $0 FRESH_FLUTTER_WEB_BUILD|--support-only NEW_OUTPUT_DIRECTORY" >&2
  exit 2
fi
# Resolve paths before staging. The ordinary staging script preserves the full
# Flutter output, then adds the marketing landing page and legal/support pages.
build=$1
if [[ "$build" != --support-only ]]; then
  build=$(realpath "$build")
fi
destination=$(realpath -m "$2")
scripts/stage-website.sh "$build" "$destination"
# Pages canonicalizes .html paths; materialize clean legal aliases.
cp "$destination/privacy.html" "$destination/privacy-policy.html"
cp "$destination/terms.html" "$destination/terms-of-service.html"
rm -f -- "$destination/.htaccess" "$destination/_redirects"
# Keep the isolated preview out of indexing. A production artifact must be
# built separately only after the live functional acceptance and owner gate.
sed -i '0,/^\/\*/s//\/*\n  X-Robots-Tag: noindex, nofollow/' "$destination/_headers"
