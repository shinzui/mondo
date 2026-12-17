"""Black-box checks of the public endpoint that Hurl cannot express: refusals
compared byte for byte, chunked and oversized bodies, the store after a
refused request, and the facts delivered for visitor responses."""

import http.client
import json
import os
from pathlib import Path
import sys
import time

from instrument_acceptance import request, sql

OWNER = "MONDO_OWNER_TOKEN"
ALLOWED = "https://www.example.com"
UNKNOWN = "instrument_01h455vb4pex5vsknk084sn0zz"


clients = iter(range(1, 1_000_000))


def public(method, path, *, headers=None, body=None, chunked=False, client=None):
    """Send one request as its own client unless one is named: the process
    trusts the loopback proxy, so X-Forwarded-For chooses the rate bucket."""
    address = client or "198.18.%d.%d" % divmod(next(clients), 256)
    headers = {"X-Forwarded-For": address} | (headers or {})
    connection = http.client.HTTPConnection("127.0.0.1", int(os.environ["MONDO_PUBLIC_HTTP_PORT"]), timeout=10)
    try:
        if chunked:
            connection.putrequest(method, path)
            for name, value in (headers or {}).items():
                connection.putheader(name, value)
            connection.putheader("Transfer-Encoding", "chunked")
            connection.endheaders()
            try:
                for start in range(0, len(body), 4096):
                    piece = body[start : start + 4096]
                    connection.send(b"%x\r\n%s\r\n" % (len(piece), piece))
                connection.send(b"0\r\n\r\n")
            except (BrokenPipeError, ConnectionResetError):
                pass
        else:
            connection.request(method, path, body, headers or {})
        response = connection.getresponse()
        data = response.read()
        return response.status, [(name, value) for name, value in response.getheaders() if name.lower() != "date"], data
    finally:
        connection.close()


def owner(method, path, status, *, key=None, body=None):
    headers = {"Content-Type": "application/json"}
    if key is not None:
        headers["Idempotency-Key"] = key
    actual, data = request(method, path, token=OWNER, headers=headers, body=None if body is None else json.dumps(body))
    assert actual == status, (method, path, actual, data)
    return data


def instrument(key, *, opened, closed=False):
    created = owner("POST", "/instruments", 201, key=key + "-create", body={"title": "Public refusal " + key, "identityPolicy": "attributed"})
    identifier = created["instrumentId"]
    owner("PUT", f"/instruments/{identifier}/draft", 200, key=key + "-draft",
          body={"consentText": "The team reads these answers.", "questions": [{"prompt": "Did you visit?", "domain": {"kind": "yesNo"}, "required": True}]})
    revision = owner("POST", f"/instruments/{identifier}/revisions", 201, key=key + "-publish", body={"draftSequence": 1, "expectedCurrentRevision": 0})
    owner("PUT", f"/instruments/{identifier}/settings", 200, key=key + "-settings", body={"voluntary": False, "retentionDays": 30})
    if opened:
        owner("POST", f"/instruments/{identifier}/open", 200, key=key + "-open", body={})
        owner("PUT", f"/instruments/{identifier}/public-access", 200, key=key + "-access", body={"enabled": True, "allowedOrigins": [ALLOWED]})
    if closed:
        owner("POST", f"/instruments/{identifier}/close", 200, key=key + "-close")
    return identifier, revision["definition"]["questions"][0]["id"]


def submission(question, count=1):
    return json.dumps({"revision": 1, "answers": [{"question": question, "answer": {"kind": "boolean", "value": True}}] * count}).encode()


def store_counts():
    return sql("""
      SELECT (SELECT count(*) FROM mondo.command_receipts WHERE actor_kind = 'visitor')
        || ',' || (SELECT count(*) FROM kiroku.streams WHERE category = 'response')
        || ',' || (SELECT count(*) FROM mondo.fact_deliveries)
    """)


def main():
    out = Path(sys.argv[1])
    draft, question = instrument("public-acceptance-draft", opened=False)
    closed, _ = instrument("public-acceptance-closed", opened=True, closed=True)
    form, form_question = instrument("public-acceptance-open", opened=True)
    headers = {"Origin": ALLOWED, "Idempotency-Key": "public-acceptance-0001", "Content-Type": "application/json"}

    # Unknown, malformed, draft and closed forms answer identically on every method.
    answers = []
    for target in (UNKNOWN, "not-an-identifier", draft, closed):
        for method in ("GET", "POST", "OPTIONS"):
            answers.append(public(method, f"/f/{target}", headers=headers, body=submission(question) if method == "POST" else None))
    assert answers[0][0] == 404 and json.loads(answers[0][2])["code"] == "form_not_found", answers[0]
    assert all(answer == answers[0] for answer in answers), answers

    # Bounds come before any lookup and create nothing, on an open and an unknown form.
    before = store_counts()
    for target in (form, UNKNOWN):
        padding = b'{"revision":1,"answers":[],"padding":"' + b"x" * 65537 + b'"}'
        status, _, data = public("POST", f"/f/{target}", headers=headers, body=padding)
        assert (status, json.loads(data)["code"]) == (413, "request_too_large"), (status, data)
        status, _, data = public("POST", f"/f/{target}", headers=headers, body=padding, chunked=True)
        assert (status, json.loads(data)["code"]) == (413, "request_too_large"), (status, data)
        status, _, data = public("POST", f"/f/{target}", headers=headers, body=submission(form_question, 201))
        assert (status, json.loads(data)["code"]) == (400, "invalid_request"), (status, data)
    assert store_counts() == before, (before, store_counts())

    # The seventh immediate submission from one client is refused the same
    # way whether or not the form exists, before any lookup.
    # The earlier checks may have spent the process-wide budget of twenty
    # submissions a second; let it refill so only the client limit applies.
    time.sleep(1.5)
    refusals = []
    for target, client in ((UNKNOWN, "198.19.0.1"), (form, "198.19.0.2")):
        answers = [public("POST", f"/f/{target}", headers=headers, body=submission(form_question, 0), client=client) for _ in range(7)]
        assert all(status != 429 for status, _, _ in answers[:6]), answers
        refusals.append(answers[6])
    assert refusals[0] == refusals[1], refusals
    status, response_headers, data = refusals[0]
    assert (status, json.loads(data)["code"]) == (429, "rate_limited"), refusals[0]
    assert ("Retry-After", "10") in response_headers, response_headers

    # The caller's trace context is ignored; the final assertions look for
    # this trace identifier in the public process's export.
    status, _, _ = public("GET", f"/f/{form}", headers={"traceparent": "00-5234567890abcdef1234567890abcdef-1234567890abcdef-01"})
    assert status == 200, status

    # Credentials change nothing, and no response sets a cookie. Each form
    # read issues a new token, so only the stable fields are compared.
    def stable(answer):
        status, response_headers, data = answer
        if status == 200 and data.startswith(b"{"):
            document = json.loads(data)
            if "token" in document:
                assert document.pop("token") and document.pop("expiresAt"), document
                data = json.dumps(document, sort_keys=True).encode()
        return status, response_headers, data

    for path in (f"/f/{form}", f"/f/{UNKNOWN}", "/instruments", "/health/ready"):
        plain = public("GET", path)
        credentialed = public("GET", path, headers={"Cookie": "session=1", "Authorization": "Bearer " + os.environ[OWNER]})
        assert stable(plain) == stable(credentialed), (path, plain, credentialed)
        assert all(name.lower() != "set-cookie" for name, _ in plain[1]), plain
    status, _, data = public("GET", "/instruments", headers={"Authorization": "Bearer " + os.environ[OWNER]})
    assert (status, json.loads(data)["code"]) == (404, "route_not_found"), (status, data)

    # Each visitor response produces exactly one delivered fact, without a subject.
    visitors = set(sql("SELECT response_id FROM mondo.response_state WHERE visitor").split())
    assert visitors, "The public suite created no visitor response."
    deadline = time.monotonic() + 30
    while True:
        rows = [json.loads(line) for line in (out / "webhook.jsonl").read_text().splitlines()]
        applied = [row["fact"] for row in rows if row["applied"] and row["fact"].get("responseId") in visitors]
        if {fact["responseId"] for fact in applied} == visitors:
            break
        assert time.monotonic() < deadline, ("Visitor facts were not delivered.", visitors, applied)
        time.sleep(0.2)
    assert len(applied) == len(visitors), applied
    assert all(fact["type"] == "response.submitted" and "subject" not in fact for fact in applied), applied
    (out / "visitor-responses").write_text("\n".join(sorted(visitors)) + "\n")


main()
