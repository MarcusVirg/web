#!/usr/bin/env bash
set -euo pipefail

base_url=${1%/}
mode=${2:-}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

get() {
  curl --silent --show-error --fail --retry 5 --retry-all-errors \
    --retry-delay 3 --connect-timeout 10 --max-time 30 \
    --dump-header "$tmp/headers" --output "$tmp/body" "$1"
}

get "$base_url/"
grep -Eiq '^content-type:.*text/html' "$tmp/headers"
echo "Homepage returned HTML"

get "$base_url/api/comments?blogId=introduction"
python3 - "$tmp/body" <<'PY'
import json
import sys
with open(sys.argv[1]) as response:
    assert isinstance(json.load(response), list), "Expected a JSON array"
PY
grep -Eiq '^cache-control:.*no-store' "$tmp/headers"
echo "Comments API returned uncached JSON"

# Use a content-hashed asset from the exact build being deployed.
shopt -s nullglob
assets=(dist/_astro/*.js)
if (( ${#assets[@]} == 0 )); then
  echo "No compiled JavaScript assets found" >&2
  exit 1
fi
get "$base_url/${assets[0]#dist/}"
grep -Eiq '^cache-control:.*max-age=31536000.*immutable' "$tmp/headers"
echo "Static asset returned immutable caching headers"

if [[ "$mode" == --production ]]; then
  status=$(curl --silent --show-error --retry 5 --retry-all-errors \
    --retry-delay 3 --max-time 30 --dump-header "$tmp/headers" \
    --output /dev/null --write-out '%{http_code}' \
    'https://www.marcusv.me/blog/introduction/?smoke=1')
  [[ "$status" == 308 ]]
  tr -d '\r' < "$tmp/headers" | grep -Fxiq 'location: https://marcusv.me/blog/introduction/?smoke=1'
  echo "Canonical hostname redirect preserved the path and query"
fi
