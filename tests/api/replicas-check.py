"""Compare fresh public replicas with and without usage exchange."""

import base64
import json
import os
from pathlib import Path
import subprocess
import sys
import time
from urllib.error import HTTPError
from urllib.request import Request, urlopen


PATH = "/f/instrument_01h455vb4pex5vsknk084sn0zz"
CLIENT = "198.51.100.211"
OTHER = "203.0.113.212"
BODY = b'{"revision": 1, "answers": []}'


def sql(statement):
    return subprocess.check_output(
        ["psql", "-XAtq", "-v", "ON_ERROR_STOP=1", "-c", statement],
        text=True,
        timeout=2,
    ).strip()


def request(url, address, method, expected):
    headers = {"X-Forwarded-For": address}
    body = None
    if method == "POST":
        headers["Content-Type"] = "application/json"
        body = BODY
    try:
        with urlopen(Request(url + PATH, body, headers, method=method), timeout=2) as response:
            raise AssertionError(("unexpected success", method, response.status))
    except HTTPError as error:
        with error:
            assert error.code == expected, (method, error.code, expected)
            code = "rate_limited" if expected == 429 else "form_not_found"
            assert json.load(error)["code"] == code
            if expected == 429:
                assert int(error.headers["Retry-After"]) > 0
            return error.code


def poll(statement, expected, deadline):
    actual = None
    while time.monotonic() < deadline:
        actual = sql(statement)
        if actual == expected:
            return
        time.sleep(0.05)
    raise AssertionError(("publication did not arrive", expected, actual))


def check(out, mode, a, b):
    until_hour = 3600 - time.time() % 3600
    if until_hour <= 10:
        time.sleep(until_hour + 0.1)
    started = time.monotonic()
    first = [request(a, CLIENT, "POST", expected) for expected in [404] * 6 + [429]]
    evidence = {"first": first}
    if mode == "local":
        evidence["second"] = [request(b, address, "POST", 404) for address in (CLIENT, OTHER)]
        assert sql("SELECT count(*) FROM mondo.public_rate_usage") == "0"
    else:
        deadline = started + 8
        poll("SELECT coalesce(sum(process_spent),0) FROM mondo.public_rate_usage", "6", deadline)
        peer_rows = """
            SELECT count(*) FROM mondo.public_rate_usage
            WHERE replica NOT IN (SELECT replica FROM mondo.public_rate_usage WHERE process_spent > 0)
              AND classes = ARRAY[0]::smallint[]
        """
        # The second B publication proves its sequential loop has already
        # applied what it collected in the first B round after A published.
        for expected_rows in ("1", "2"):
            request(b, OTHER, "GET", 404)
            poll(peer_rows, expected_rows, deadline)
        evidence["second"] = [request(b, CLIENT, "POST", 429), request(b, OTHER, "POST", 404)]
        assert time.monotonic() < deadline, "The checks crossed the first refill window."
        lengths = sql("""
            SELECT DISTINCT octet_length(digest)
            FROM mondo.public_rate_usage, unnest(scopes, digests) AS entry(scope, digest)
            WHERE scope IN (0, 1)
            ORDER BY 1
        """)
        evidence["digestBytes"] = [int(length) for length in lengths.splitlines()]
        assert evidence["digestBytes"] == [16]
    evidence_file = out / "replicas-check.json"
    results = json.loads(evidence_file.read_text()) if evidence_file.exists() else {}
    results[mode] = evidence
    evidence_file.write_text(json.dumps(results, indent=2) + "\n")


def privacy(out):
    digests = sql("""
        SELECT DISTINCT encode(digest, 'hex')
        FROM mondo.public_rate_usage, unnest(digests) digest
        WHERE octet_length(digest) = 16
    """).splitlines()
    assert digests, "No usage digests were available to check telemetry."
    markers = {CLIENT.encode(), OTHER.encode()}
    markers.update(os.environ[name].encode() for name in (
        "MONDO_PUBLIC_FORM_TOKEN_KEY", "MONDO_VISITOR_LOOKUP_KEY",
        "MONDO_RECEIPT_FINGERPRINT_KEY", "MONDO_RECEIPT_PREVIOUS_FINGERPRINT_KEYS",
    ))
    for digest in digests:
        raw = bytes.fromhex(digest)
        markers.update((raw, digest.encode(), digest.upper().encode(),
                        base64.b64encode(raw).rstrip(b"="), base64.urlsafe_b64encode(raw).rstrip(b"=")))
    for mode in ("local", "postgres"):
        for side in ("a", "b"):
            label = f"replicas-{mode}-{side}"
            logs = (out / f"{label}.log").read_bytes()
            traces = (out / f"{label}.otlp").read_bytes()
            metrics = (out / f"{label}.metrics.otlp").read_bytes()
            assert b"POST /f/{instrumentId}" in traces
            assert (b"mondo.public.rate_exchanges" in metrics) == (mode == "postgres")
            assert all(marker not in payload for payload in (logs, traces, metrics) for marker in markers), label


out = Path(sys.argv[1])
mode = sys.argv[2]
if mode == "privacy":
    privacy(out)
else:
    check(out, mode, *sys.argv[3:])
