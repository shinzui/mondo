# Boundary review harness

The attack scripts of the first boundary review of the public endpoint,
[REV-1](../../../docs/reviews/1-boundary-review-of-the-public-endpoint-before-first-exposure.md).
They are kept so that a later review can rerun them against the fixes, not as
a test suite: they print what they observe and assert little.

`up.sh` starts an isolated PostgreSQL with statement logging, then
`mondo-server`, `mondo-worker` and `mondo-public` under their own roles, in
`.artifacts/boundary-review/harness` (override with `BOUNDARY_HARNESS`). It
saves a PID file for every process, and `down.sh` stops only those. Build the
binaries first with `cabal build all`.

```bash
nix develop -c tests/security/boundary-review/up.sh
tests/security/boundary-review/q.sh tests/security/boundary-review/fixtures.sh
tests/security/boundary-review/q.sh python3 tests/security/boundary-review/oracle.py
TRUSTED=127.0.0.1/32 tests/security/boundary-review/q.sh tests/security/boundary-review/pub.sh
nix develop -c tests/security/boundary-review/down.sh
```

`pub.sh` restarts only the public process, for example trusting the loopback
proxy so that each request can name its client in `X-Forwarded-For`.
`role.sh`, `role2.sh` and `role3.sql` run as the public database role. Each
block of `role3.sql` is rolled back. `cap.py` and `echo.py` write fixtures
that `discard.py` reads, so run them first. `discard.py` also expects
`$H/run/invited.json`, an invited response on the owner's instrument, which the
review created by hand through the invitation API.
