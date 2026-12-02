#!/usr/bin/env bash
set -euo pipefail

version="${1:-}"
if [[ $# -ne 1 || ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+([.-][[:alnum:]]+)*$ ]]; then
  echo "Provide a release version in X.Y.Z form." >&2
  exit 2
fi

major="${version%%.*}"
if [[ "$major" =~ ^0*[0-2]$ ]]; then
  printf 'Release %s is below v3.0.0 for this checkout. Cut v2 releases from v2-compatible code.\n' "$version" >&2
  exit 1
fi
