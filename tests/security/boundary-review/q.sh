#!/usr/bin/env bash
# Run a command from the repository root in the dev shell with the
# harness's variables, e.g. q.sh python3 tests/security/boundary-review/rate.py
ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../.." && pwd)
H=${BOUNDARY_HARNESS:-$ROOT/.artifacts/boundary-review/harness}
cd "$ROOT"
exec nix --quiet develop -c bash -c "source $H/run/env.sh; \"\$@\"" bash "$@" 2> >(grep -v '^Using saved\|^WARNING: git-hooks\|^warning:' >&2)
