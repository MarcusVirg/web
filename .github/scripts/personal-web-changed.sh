#!/usr/bin/env bash
# Print whether the event changes anything under sites/personal-web/.
set -euo pipefail

case "$1" in
  pull_request)
    base=$(git merge-base "$2" "$3")
    head=$3
    ;;
  push)
    base=$2
    head=$3
    # The first push of a branch has no previous commit.
    if [[ "$base" =~ ^0+$ ]]; then
      base=$(git hash-object -t tree /dev/null)
    fi
    ;;
  workflow_dispatch)
    # An explicit manual deployment is an intentional override.
    echo true
    exit 0
    ;;
  *)
    echo "Unsupported event: $1" >&2
    exit 2
    ;;
esac

if git diff --quiet --no-renames "$base" "$head" -- sites/personal-web/; then
  echo false
else
  status=$?
  if [[ "$status" != 1 ]]; then
    exit "$status"
  fi
  echo true
fi
