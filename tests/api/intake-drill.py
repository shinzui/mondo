"""The intake drill: 4,000 submissions to one public form with a daily cap of
25, sent as many clients through the trusted loopback proxy, in four groups:
no token; a fresh token sent at once with the decoy filled; valid tokens from
one address as fast as it can; valid waited tokens from 200 addresses. The
cap holds, the facts and receipts match it, and the owner's report accounts
for every submission.

`run` sends the drill; `restarted` runs after the public process was stopped
before its next flush and started again."""

import concurrent.futures
import datetime
import http.client
import json
import os
from pathlib import Path
import sys
import time

from instrument_acceptance import request, sql

OWNER = "MONDO_OWNER_TOKEN"
OTHER = "MONDO_OTHER_TOKEN"
ALLOWED = "https://www.example.com"
CAP = 25
MARKER = "drill-answer-7c41e9"


def public(method, path, client, *, body=None):
    headers = {"X-Forwarded-For": client}
    if body is not None:
        headers["Content-Type"] = "application/json"
    connection = http.client.HTTPConnection("127.0.0.1", int(os.environ["MONDO_PUBLIC_HTTP_PORT"]), timeout=10)
    try:
        connection.request(method, path, None if body is None else json.dumps(body), headers)
        response = connection.getresponse()
        return response.status, response.read()
    finally:
        connection.close()


def address(index):
    return f"203.0.113.{index}"


def owner(method, path, status, *, key=None, body=None, token=OWNER):
    headers = {"Content-Type": "application/json"}
    if key is not None:
        headers["Idempotency-Key"] = key
    actual, data = request(method, path, token=token, headers=headers, body=None if body is None else json.dumps(body))
    assert actual == status, (method, path, actual, data)
    return data


def instrument(key, cap):
    created = owner("POST", "/instruments", 201, key=key + "-create", body={"title": "Intake drill " + key, "identityPolicy": "attributed"})
    identifier = created["instrumentId"]
    owner("PUT", f"/instruments/{identifier}/draft", 200, key=key + "-draft", body={
        "consentText": "The team reads these answers.",
        "questions": [
            {"prompt": "Did you visit?", "domain": {"kind": "yesNo"}, "required": True},
            {"prompt": "Anything else?", "domain": {"kind": "text", "maxLength": 200}, "required": False},
        ],
    })
    revision = owner("POST", f"/instruments/{identifier}/revisions", 201, key=key + "-publish", body={"draftSequence": 1, "expectedCurrentRevision": 0})
    owner("PUT", f"/instruments/{identifier}/settings", 200, key=key + "-settings", body={"voluntary": False, "retentionDays": 30})
    owner("POST", f"/instruments/{identifier}/open", 200, key=key + "-open", body={})
    owner("PUT", f"/instruments/{identifier}/public-access", 200, key=key + "-access",
          body={"enabled": True, "allowedOrigins": [ALLOWED], "dailyCap": cap})
    questions = [question["id"] for question in revision["definition"]["questions"]]
    return identifier, questions


def answers(questions, token=None, decoy=None):
    body = {"revision": 1, "answers": [
        {"question": questions[0], "answer": {"kind": "boolean", "value": True}},
        {"question": questions[1], "answer": {"kind": "text", "value": MARKER}},
    ]}
    if token is not None:
        body["token"] = token
    if decoy is not None:
        body["website"] = decoy
    return body


def tokens(form, clients):
    """One form read per client, in parallel; each read issues a token."""
    def read(client):
        status, data = public("GET", f"/f/{form}", client)
        assert status == 200, (status, data)
        return json.loads(data)["token"]
    with concurrent.futures.ThreadPoolExecutor(8) as pool:
        return list(pool.map(read, clients))


def wait_for_utc_day():
    now = datetime.datetime.now(datetime.timezone.utc)
    midnight = (now + datetime.timedelta(days=1)).replace(hour=0, minute=0, second=0, microsecond=0)
    if (midnight - now).total_seconds() < 300:
        time.sleep((midnight - now).total_seconds() + 5)


def stored_submissions(form):
    return int(sql(f"SELECT coalesce(sum(count), 0) FROM mondo.public_intake_counts WHERE instrument_id = '{form}' AND outcome <> 'read'"))


def admitted(form):
    return int(sql(f"SELECT coalesce(sum(count), 0) FROM mondo.public_intake_counts WHERE instrument_id = '{form}' AND outcome = 'accepted'"))


def hour_floor(moment):
    return moment.replace(minute=0, second=0, microsecond=0)


def stamp(moment):
    return moment.strftime("%Y-%m-%dT%H:%M:%SZ")


def report(form, start, token=OWNER):
    end = hour_floor(datetime.datetime.now(datetime.timezone.utc)) + datetime.timedelta(hours=1)
    return request("GET", f"/instruments/{form}/intake?from={stamp(hour_floor(start))}&to={stamp(end)}", token=token)


def run(out, scratch):
    wait_for_utc_day()
    started = datetime.datetime.now(datetime.timezone.utc)
    form, questions = instrument("intake-drill", CAP)
    second, second_questions = instrument("intake-drill-second", 1000)
    path = f"/f/{form}"
    issued = []
    outcomes = []

    def submit(client, body):
        status, data = public("POST", path, client, body=body)
        outcomes.append(status)
        return status, data

    # Group A: no token, from 49 addresses.
    for index in range(1000):
        submit(address(201 + index % 49), answers(questions))

    # Group B: a fresh token sent at once, with the decoy filled.
    fresh = tokens(form, [address(201 + index % 49) for index in range(1000)])
    issued += fresh
    for index, token in enumerate(fresh):
        submit(address(201 + index % 49), answers(questions, token, decoy="https://spam.example"))

    # Group C: valid waited tokens from one address, as fast as it can.
    hurried = tokens(form, [address(1 + index % 200) for index in range(1000)])
    issued += hurried
    time.sleep(1.5)
    for token in hurried:
        submit(address(254), answers(questions, token))

    # Group D: valid waited tokens from 200 addresses. The first hundred are
    # paced under the process-wide limit so that at least the cap's worth of
    # valid attempts reach the guard; the rest go at once.
    patient = tokens(form, [address(1 + index % 200) for index in range(1000)])
    issued += patient
    time.sleep(1.5)
    for index, token in enumerate(patient):
        submit(address(1 + index % 200), answers(questions, token))
        if index < 100:
            time.sleep(0.07)

    assert len(outcomes) == 4000, len(outcomes)
    received = sum(1 for status in outcomes if status == 200)
    assert outcomes.count(429) > 0 and received >= CAP, (received, outcomes.count(429))

    # A real visitor of another form, from a new address after the buckets refill.
    time.sleep(1.5)
    [token] = tokens(second, [address(252)])
    issued.append(token)
    time.sleep(1.1)
    status, data = public("POST", f"/f/{second}", address(252), body=answers(second_questions, token))
    assert (status, data) == (200, b'{"status":"received"}'), (status, data)
    assert sql(f"SELECT count(*) FROM mondo.response_state WHERE visitor AND instrument_id = '{second}'") == "1"

    # The cap held, and every admission has one receipt.
    assert sql(f"SELECT count(*) FROM mondo.response_state WHERE visitor AND instrument_id = '{form}'") == str(CAP)
    assert sql(f"SELECT count(*) FROM mondo.command_receipts receipt JOIN mondo.response_state state ON state.response_id = receipt.resource_id WHERE receipt.actor_kind = 'visitor' AND state.instrument_id = '{form}'") == str(CAP)
    assert admitted(form) == CAP, admitted(form)

    # After a flush the counts account for every submission, one row per
    # hour and outcome.
    deadline = time.monotonic() + 30
    while stored_submissions(form) < 4000:
        assert time.monotonic() < deadline, ("The counts were not flushed.", stored_submissions(form))
        time.sleep(0.5)
    assert stored_submissions(form) == 4000, stored_submissions(form)
    assert sql(f"SELECT count(*) - count(DISTINCT (hour, outcome)) FROM mondo.public_intake_counts WHERE instrument_id = '{form}'") == "0"
    status, data = report(form, started)
    assert status == 200, (status, data)
    total = data["accepted"] + sum(count for hour in data["hours"] for outcome, count in hour["outcomes"].items() if outcome != "read")
    assert (data["accepted"], total) == (CAP, 4000), data
    status, _ = report(form, started, token=OTHER)
    assert status == 404, status

    # Each admission produced one delivered fact, and the full cap one more.
    deadline = time.monotonic() + 60
    while True:
        rows = [json.loads(line) for line in (out / "webhook.jsonl").read_text().splitlines()]
        facts = {row["fact"]["eventId"]: row["fact"] for row in rows if row["applied"] and row["fact"].get("instrumentId") == form}
        submitted = [fact for fact in facts.values() if fact["type"] == "response.submitted"]
        limits = [fact for fact in facts.values() if fact["type"] == "instrument.intake_limit_reached"]
        if len(submitted) == CAP and len(limits) == 1:
            break
        assert time.monotonic() < deadline, ("Drill facts were not delivered.", len(submitted), len(limits))
        time.sleep(0.5)
    assert len({fact["responseId"] for fact in submitted}) == CAP
    assert (limits[0]["cap"], limits[0]["date"]) == (CAP, started.date().isoformat()), limits
    assert all("subject" not in fact for fact in submitted), submitted

    # Refusals the process will not live to flush.
    for index in range(3):
        status, _ = public("POST", path, address(240 + index), body=answers(questions, issued[index]))
        assert status in (200, 429), status

    stored = dict(line.split("|") for line in sql(f"SELECT outcome || '|' || sum(count) FROM mondo.public_intake_counts WHERE instrument_id = '{form}' GROUP BY outcome").splitlines())
    (out / "intake-drill.json").write_text(json.dumps({"statuses": {str(code): outcomes.count(code) for code in sorted(set(outcomes))}, "stored": stored, "facts": len(submitted), "limits": len(limits)}, indent=2))
    (scratch / "drill").write_text(json.dumps({"form": form, "questions": questions, "started": stamp(started), "tokens": issued}))


def restarted(out, scratch):
    drill = json.loads((scratch / "drill").read_text())
    form = drill["form"]
    started = datetime.datetime.strptime(drill["started"], "%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=datetime.timezone.utc)
    # The admissions were counted with the responses, not in the lost buffer.
    assert admitted(form) == CAP, admitted(form)
    status, data = report(form, started)
    assert status == 200 and data["accepted"] == CAP, (status, data)
    # The restarted process still refuses at the full cap.
    [token] = tokens(form, [address(199)])
    time.sleep(1.1)
    status, data = public("POST", f"/f/{form}", address(198), body=answers(drill["questions"], token))
    assert status == 429 and json.loads(data)["code"] == "rate_limited", (status, data)
    assert sql(f"SELECT count(*) FROM mondo.response_state WHERE visitor AND instrument_id = '{form}'") == str(CAP)

    # No log line and no exported span names a drill client, a token or an answer.
    everything = b"".join(path.read_bytes() for path in out.iterdir() if path.suffix in (".log", ".otlp"))
    assert b"203.0.113." not in everything
    assert MARKER.encode() not in everything
    found = [token for token in drill["tokens"] if token.encode() in everything]
    assert not found, found[:3]


phase, out, scratch = sys.argv[1], Path(sys.argv[2]), Path(sys.argv[3])
{"run": run, "restarted": restarted}[phase](out, scratch)
