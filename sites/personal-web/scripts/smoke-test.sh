#!/usr/bin/env bash
set -euo pipefail

base_url=${1%/}
mode=${2:-}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

request() {
  local url=$1
  local expected=${2:-200}
  local status

  echo "GET $url (expected HTTP $expected)"
  # Retry transient network/server failures, but not bot challenges or other 403s.
  if ! status=$(curl --silent --show-error --retry 5 --retry-connrefused \
    --retry-delay 3 --connect-timeout 10 --max-time 30 \
    --dump-header "$tmp/headers" --output "$tmp/body" --write-out '%{http_code}' "$url"); then
    echo "Request failed before a successful HTTP response (status: ${status:-unknown})" >&2
    return 1
  fi

  echo "HTTP $status"
  # Log only selected response headers, never cookies or response bodies.
  grep -Ei '^(cf-ray|cf-mitigated|content-type|cache-control|location):' "$tmp/headers" || true
  if [[ "$status" != "$expected" ]]; then
    if grep -Eiq '^cf-mitigated:[[:space:]]*challenge' "$tmp/headers"; then
      echo "Cloudflare issued a managed challenge; check Security Events using the Ray ID above." >&2
    else
      echo "Unexpected HTTP status: $status (expected $expected)" >&2
    fi
    return 1
  fi
}

assert_header() {
  local pattern=$1
  local description=$2
  if ! grep -Eiq "$pattern" "$tmp/headers"; then
    echo "Unexpected response headers: $description" >&2
    return 1
  fi
}

request "$base_url/"
assert_header '^content-type:.*text/html' 'expected HTML'
echo "Homepage returned HTML"

request "$base_url/api/comments?blogId=introduction"
python3 - "$tmp/body" <<'PY'
import json
import sys
with open(sys.argv[1]) as response:
    assert isinstance(json.load(response), list), "Expected a JSON array"
PY
assert_header '^cache-control:.*no-store' 'expected no-store for comments API'
echo "Comments API returned uncached JSON"

# Use a content-hashed asset from the exact build being deployed.
shopt -s nullglob
assets=(dist/_astro/*.js)
if (( ${#assets[@]} == 0 )); then
  echo "No compiled JavaScript assets found" >&2
  exit 1
fi
request "$base_url/${assets[0]#dist/}"
assert_header '^cache-control:.*max-age=31536000.*immutable' 'expected immutable asset caching'
echo "Static asset returned immutable caching headers"

if [[ "$mode" == --production ]]; then
  request 'https://www.marcusv.me/blog/introduction/?smoke=1' 308
  if ! tr -d '\r' < "$tmp/headers" | grep -Fxiq 'location: https://marcusv.me/blog/introduction/?smoke=1'; then
    echo "Canonical hostname redirect did not preserve the path and query" >&2
    exit 1
  fi
  echo "Canonical hostname redirect preserved the path and query"
fi
