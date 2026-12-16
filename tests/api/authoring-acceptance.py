import concurrent.futures
import copy
import json
from pathlib import Path
import subprocess
import sys
import time
from urllib.parse import urlencode

from instrument_acceptance import create, request, sql


OWNER = "MONDO_OWNER_TOKEN"
AGENT = "MONDO_AGENT_OWNER_TOKEN"


def call(instrument, method, suffix, status, *, key=None, body=None, token=OWNER, code=None):
    headers = {"Content-Type": "application/json"}
    if key:
        headers["Idempotency-Key"] = key
    received, reply = request(
        method, f"/instruments/{instrument}/{suffix}",
        token=token, headers=headers, body=json.dumps(body) if body is not None else None,
    )
    assert received == status, (method, suffix, status, received, reply)
    if code is not None:
        assert reply["code"] == code, reply
    return reply


def new_instrument(key):
    status, result = create(key)
    assert status == 201, (status, result)
    return result["instrumentId"]


def mock_definition():
    return {
        "consentText": "The team reads this feedback.",
        "questions": [
            {"prompt": "Would you repeat it?", "domain": {"kind": "yesNo"}, "required": True},
            {"prompt": "Which?", "domain": {"kind": "singleChoice", "options": [{"key": "web", "label": "Web"}, {"key": "cli", "label": "CLI"}]}, "required": False},
            {"prompt": "How easy?", "domain": {"kind": "scale", "low": 1, "high": 5, "lowLabel": "Hard", "highLabel": "Easy"}, "required": True},
            {"prompt": "Why?", "domain": {"kind": "text", "maxLength": 200}, "required": False},
        ],
    }


def publish(instrument, draft, current, status, *, key, code=None, token=OWNER):
    return call(
        instrument, "POST", "revisions", status, key=key, token=token, code=code,
        body={"draftSequence": draft["sequenceNumber"], "expectedCurrentRevision": current},
    )


def test_lifecycle_and_outbox(directory):
    instrument = new_instrument("authoring-primary")
    draft = call(instrument, "PUT", "draft", 200, key="primary-draft", body=mock_definition(), token=AGENT)
    assert draft["problems"] == []
    assert len({question["id"] for question in draft["definition"]["questions"]}) == 4
    assert draft == call(instrument, "PUT", "draft", 200, key="primary-draft", body=mock_definition(), token=AGENT)
    publish(instrument, draft, 0, 403, key="agent-publication", code="publish_requires_person", token=AGENT)
    call(instrument, "GET", "draft", 404, token="MONDO_OTHER_TOKEN", code="instrument_not_found")

    sql("""
      CREATE FUNCTION mondo.abort_publication() RETURNS trigger LANGUAGE plpgsql
      AS $$ BEGIN RAISE EXCEPTION 'acceptance rollback'; END $$;
      CREATE TRIGGER abort_publication BEFORE INSERT ON mondo.revisions
      FOR EACH ROW EXECUTE FUNCTION mondo.abort_publication();
    """)
    try:
        publish(instrument, draft, 0, 503, key="primary-rollback", code="dependency_unavailable")
        assert sql("SELECT count(*) FROM mondo.fact_deliveries") == "0"
        assert sql("SELECT count(*) FROM keiro.keiro_outbox") == "0"
        assert sql("SELECT count(*) FROM mondo.revisions") == "0"
        assert sql("SELECT count(*) FROM mondo.command_receipts WHERE request_key='primary-rollback'") == "0"
    finally:
        sql("DROP TRIGGER abort_publication ON mondo.revisions; DROP FUNCTION mondo.abort_publication()")

    revision = publish(instrument, draft, 0, 201, key="primary-publication")
    assert revision == publish(instrument, draft, 0, 201, key="primary-publication")
    assert revision == call(instrument, "GET", "revisions/1", 200)
    assert sql("SELECT count(*) FROM mondo.revisions") == "1"
    assert sql("SELECT count(*) FROM keiro.keiro_outbox") == "1"
    assert sql("SELECT count(*) FROM keiro.keiro_outbox WHERE convert_from(payload_bytes, 'UTF8') LIKE '%owner%'") == "0"
    for mutation in ("UPDATE mondo.revisions SET published_by='changed'", "DELETE FROM mondo.revisions"):
        completed = subprocess.run(
            ["psql", "-XAtq", "--set=ON_ERROR_STOP=1", "-c", f"SET ROLE mondo_runtime_test; {mutation}"],
            capture_output=True, text=True,
        )
        assert completed.returncode != 0 and "permission denied" in completed.stderr

    call(instrument, "POST", "open", 422, key="primary-unconfigured", body={}, code="retention_period_required")
    call(instrument, "PUT", "settings", 200, key="primary-settings", body={"voluntary": True, "retentionDays": 90})
    opened = call(instrument, "POST", "open", 200, key="primary-open", body={})
    assert opened["state"] == "open" and opened["retentionDays"] == 90
    call(instrument, "PUT", "settings", 409, key="primary-fixed", body={"voluntary": False}, code="settings_fixed")
    call(instrument, "PUT", "identity-policy", 409, key="primary-policy", body={"identityPolicy": "anonymous"}, code="identity_policy_fixed")
    close = call(instrument, "POST", "close", 200, key="primary-close")
    assert close == call(instrument, "POST", "close", 200, key="primary-close-noop")
    assert close["state"] == "closed"
    assert sql("SELECT count(*) FROM keiro.keiro_outbox") == "3"
    assert sql("SELECT count(*) FROM kiroku.events WHERE event_type='InstrumentClosed'") == "1"
    call(instrument, "POST", "open", 409, key="primary-reopen", body={}, code="instrument_closed")

    deadline = time.monotonic() + 25
    while True:
        trace = directory / "webhook.jsonl"
        rows = [json.loads(line) for line in trace.read_text().splitlines()] if trace.exists() else []
        if len(rows) >= 5:
            break
        assert time.monotonic() < deadline, rows
        time.sleep(0.15)
    assert len(rows) == 5, rows
    assert all(row["fact"]["instrumentId"] == instrument for row in rows)
    assert {row["fact"]["type"] for row in rows} == {"revision.published", "instrument.opened", "instrument.closed"}
    assert len({row["fact"]["eventId"] for row in rows}) == 3, rows
    assert sum(row["applied"] for row in rows) == 3, rows
    assert sum(row["status"] == 500 for row in rows) == 1
    assert sum(row["status"] is None for row in rows) == 1
    assert all(set(row["fact"]) == {"type", "eventId", "schemaVersion", "occurredAt", "instrumentId", "revision", "actor"} for row in rows)
    assert all(row["fact"]["actor"] == "owner" and row["fact"]["schemaVersion"] == 1 for row in rows)


def test_revision_history(directory):
    instrument = new_instrument("authoring-history")
    draft = call(instrument, "PUT", "draft", 200, key="history-draft", body=mock_definition())
    first = publish(instrument, draft, 0, 201, key="history-first")
    definition = copy.deepcopy(draft["definition"])
    question = definition["questions"].pop(2)
    definition["questions"][0]["prompt"] = "Would you do this again?"
    second_draft = call(instrument, "PUT", "draft", 200, key="history-omit", body=definition)

    def compete(key):
        return request("POST", f"/instruments/{instrument}/revisions", token=OWNER,
                       headers={"Idempotency-Key": key, "Content-Type": "application/json"},
                       body=json.dumps({"draftSequence": second_draft["sequenceNumber"], "expectedCurrentRevision": 1}))

    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
        outcomes = list(pool.map(compete, ["history-race-one", "history-race-two"]))
    assert sorted(status for status, _ in outcomes) == [201, 409], outcomes
    assert first == call(instrument, "GET", "revisions/1", 200)
    assert call(instrument, "GET", "revisions/2", 200)["definition"]["questions"][0]["prompt"] == "Would you do this again?"

    question["domain"] = {"kind": "number", "low": 1, "high": 5}
    definition["questions"].append(question)
    incompatible = call(instrument, "PUT", "draft", 200, key="history-return", body=definition)
    problem = publish(instrument, incompatible, 2, 422, key="history-invalid", code="question_domain_changed")
    assert problem["errors"][0]["questionId"] == question["id"]
    publish(instrument, second_draft, 2, 409, key="history-stale", code="draft_changed")

    first_page = call(instrument, "GET", "revisions?first=1", 200)
    assert [edge["node"]["revision"] for edge in first_page["edges"]] == [1]
    assert first_page["pageInfo"]["hasNextPage"] is True
    next_page = call(instrument, "GET", "revisions?" + urlencode({"first": 1, "after": first_page["pageInfo"]["endCursor"]}), 200)
    assert [edge["node"]["revision"] for edge in next_page["edges"]] == [2]
    previous_page = call(instrument, "GET", "revisions?" + urlencode({"last": 1, "before": next_page["pageInfo"]["startCursor"]}), 200)
    assert [edge["node"]["revision"] for edge in previous_page["edges"]] == [1]
    call(instrument, "GET", "revisions?first=1&last=1", 400, code="mixed_pagination_directions")
    (directory / "revision-instrument-id").write_text(instrument)


def test_replacement_race():
    instrument = new_instrument("authoring-draft-race")
    draft = call(instrument, "PUT", "draft", 200, key="draft-race-first", body=mock_definition())
    replacement = copy.deepcopy(draft["definition"])
    replacement["questions"][0]["prompt"] = "This replacement was never reviewed."
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
        sent = pool.submit(
            request, "POST", f"/instruments/{instrument}/revisions",
            token=OWNER, headers={"Idempotency-Key": "draft-race-publish", "Content-Type": "application/json"},
            body=json.dumps({"draftSequence": draft["sequenceNumber"], "expectedCurrentRevision": 0}),
        )
        updated = pool.submit(call, instrument, "PUT", "draft", 200, key="draft-race-replacement", body=replacement)
        assert updated.result()["sequenceNumber"] == 2
        status, response = sent.result()
    if status == 201:
        assert response["definition"] == draft["definition"], response
        assert call(instrument, "GET", "revisions/1", 200) == response
    else:
        assert (status, response["code"]) == (409, "draft_changed"), (status, response)
        call(instrument, "GET", "revisions/1", 404, code="instrument_not_found")


def setup_purge(directory):
    instrument = new_instrument("authoring-purged-fact")
    draft = call(instrument, "PUT", "draft", 200, key="purged-draft", body=mock_definition())
    (directory / "purge-instrument-id").write_text(instrument)
    (directory / "purge-draft.json").write_text(json.dumps(draft))


def purge_outbox_delivery(directory):
    instrument = (directory / "purge-instrument-id").read_text()
    draft = json.loads((directory / "purge-draft.json").read_text())
    publish(instrument, draft, 0, 201, key="purged-publication")
    delivery = sql(f"DELETE FROM mondo.fact_deliveries WHERE instrument_id='{instrument}' RETURNING outbox_id")
    assert delivery, "The live transaction did not create a fact row."
    (directory / "purge-outbox-id").write_text(delivery)


def verify_purged(directory):
    instrument = (directory / "purge-instrument-id").read_text()
    delivery = (directory / "purge-outbox-id").read_text()
    deadline = time.monotonic() + 15
    while sql(f"SELECT status FROM keiro.keiro_outbox WHERE outbox_id='{delivery}'") != "rejected":
        assert time.monotonic() < deadline, "The worker did not suppress a purged mapping."
        time.sleep(0.1)
    with (directory / "webhook.jsonl").open() as received:
        assert all(json.loads(line)["fact"]["instrumentId"] != instrument for line in received)


if __name__ == "__main__":
    directory = Path(sys.argv[1])
    stage = sys.argv[2] if len(sys.argv) > 2 else "main"
    if stage == "main":
        test_lifecycle_and_outbox(directory)
        test_revision_history(directory)
        test_replacement_race()
    else:
        {"setup-purge": setup_purge, "purge": purge_outbox_delivery, "verify-purged": verify_purged}[stage](directory)
