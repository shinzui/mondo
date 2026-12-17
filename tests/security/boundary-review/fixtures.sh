#!/usr/bin/env bash
# Write the instruments most scripts read from $H/run/fixtures.txt, one
# "<state> <json>" line each. Run through q.sh after up.sh.
set -euo pipefail
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
: > "$H/run/fixtures.txt"
for state in draft private public closed off; do
  printf '%s %s\n' "$state" "$(python3 "$here/mk.py" "$state")" >> "$H/run/fixtures.txt"
done
