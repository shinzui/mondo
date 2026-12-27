import concurrent.futures
import http.client
import json
import os
import subprocess
import sys
import time


def sql(statement):
    return subprocess.check_output(
        ["psql", "-XAtq", "--set=ON_ERROR_STOP=1", "-c", statement], text=True
    ).strip()


def request(method, path, *, token, headers=None, body=None, wait=10, raw_response=False, include_headers=False):
    connection = http.client.HTTPConnection(
        "127.0.0.1", int(os.environ["MONDO_HTTP_PORT"]), timeout=wait
    )
    authorization = {"Authorization": "Bearer " + os.environ[token]} if token is not None else {}
    request_headers = authorization | (headers or {})
    try:
        connection.request(method, path, body, request_headers)
        response = connection.getresponse()
        data = response.read()
        payload = data if raw_response else json.loads(data)
        if include_headers:
            return response.status, payload, {key.lower(): value for key, value in response.getheaders()}
        return response.status, payload
    finally:
        connection.close()


def create(key, title="Workshop", policy="attributed", wait=10, trace=False, token="MONDO_OWNER_TOKEN"):
    headers = {
        "Content-Type": "application/json",
        "Idempotency-Key": key,
    }
    if trace:
        headers["traceparent"] = "00-4234567890abcdef1234567890abcdef-1234567890abcdef-01"
    return request(
        "POST", "/instruments",
        token=token, headers=headers, wait=wait,
        body=json.dumps({"title": title, "identityPolicy": policy}),
    )


def eventually_create(key, timeout=15):
    deadline = time.monotonic() + timeout
    while True:
        status, body = create(key)
        if status == 201:
            return body["instrumentId"]
        assert (status, body["code"]) == (503, "view_pending"), (status, body)
        assert time.monotonic() < deadline, body
        time.sleep(0.1)


def receipt(key):
    return sql(f"SELECT resource_id FROM mondo.command_receipts WHERE request_key='{key}' AND committed_position IS NOT NULL")


def created_events():
    return int(sql("SELECT count(*) FROM kiroku.events WHERE event_type='InstrumentCreated'"))


def before_worker():
    # Abort the transaction after the receipt claim while the inline writer is
    # running. This test hook lives only in the leased database.
    sql("""
        CREATE FUNCTION mondo.acceptance_abort() RETURNS trigger LANGUAGE plpgsql
        AS $$ BEGIN RAISE EXCEPTION 'acceptance rollback'; END; $$;
        CREATE TRIGGER acceptance_abort BEFORE INSERT ON mondo.instrument_state
        FOR EACH ROW EXECUTE FUNCTION mondo.acceptance_abort();
    """)
    try:
        status, body = create("rollback")
        assert (status, body["code"]) == (503, "dependency_unavailable"), (status, body)
        assert not receipt("rollback")
        assert sql("SELECT count(*) FROM mondo.command_receipts") == "0"
        assert created_events() == 0
    finally:
        sql("DROP TRIGGER acceptance_abort ON mondo.instrument_state; DROP FUNCTION mondo.acceptance_abort()")

    status, body = create("silent", policy="confidential")
    assert (status, body["code"]) == (422, "identity_policy_not_supported"), (status, body)
    assert sql("SELECT count(*) FROM mondo.command_receipts") == "0"
    assert created_events() == 0

    def invalid(method, path, expected, headers=None, body=None):
        status, problem = request(method, path, token="MONDO_OWNER_TOKEN", headers=headers, body=body)
        assert (status, problem["code"]) == expected, (status, problem)

    invalid("GET", "/instruments/noncanonical", (400, "invalid_request"))
    invalid("PUT", "/instruments", (405, "method_not_allowed"))
    invalid("GET", "/unknown", (404, "route_not_found"))
    headers = {"Content-Type": "application/json", "Idempotency-Key": "invalid-data"}
    invalid("POST", "/instruments", (400, "invalid_request"), headers, '{"hidden-marker":')
    invalid("POST", "/instruments", (413, "request_too_large"), headers, "x" * 4097)

    try:
        create("lost-response", wait=0.2, trace=True)
    except TimeoutError:
        pass
    else:
        raise AssertionError("The client must leave before the view wait ends.")
    status, body = create("lost-response")
    assert (status, body["code"]) == (503, "view_pending"), (status, body)
    assert receipt("lost-response")
    assert created_events() == 1
    assert sql("SELECT count(*) FROM mondo.instruments") == "0"


def after_worker():
    assert eventually_create("lost-response") == receipt("lost-response")
    assert created_events() == 1
    with concurrent.futures.ThreadPoolExecutor(max_workers=50) as pool:
        replies = list(pool.map(lambda _: create("concurrent"), range(50)))
    assert all(status == 201 for status, _ in replies), replies
    identifiers = {body["instrumentId"] for _, body in replies}
    assert identifiers == {receipt("concurrent")}
    assert created_events() == 2

    identifier = receipt("concurrent")
    sql("UPDATE mondo.command_receipts SET expires_at=statement_timestamp() WHERE request_key='concurrent'")
    replacement = eventually_create("concurrent")
    assert replacement != identifier
    assert created_events() == 3

    status, body = create("agent", token="MONDO_AGENT_OWNER_TOKEN")
    assert status == 201, (status, body)
    identifier = body["instrumentId"]
    status, body = create("agent", token="MONDO_AGENT_OTHER_TOKEN")
    assert (status, body["code"]) == (409, "request_key_conflict"), (status, body)
    status, body = request("GET", f"/instruments/{identifier}", token="MONDO_AGENT_OTHER_TOKEN")
    assert (status, body["code"]) == (404, "instrument_not_found"), (status, body)
    assert created_events() == 4


def rewind_worker():
    previous = sql("UPDATE kiroku.subscriptions SET last_seen=0 WHERE last_seen > 0 AND subscription_name='mondo-instrument-projection' RETURNING subscription_name")
    assert previous == "mondo-instrument-projection", previous


def after_restart():
    assert eventually_create("lost-response") == receipt("lost-response")
    deadline = time.monotonic() + 15
    while int(sql("SELECT last_seen FROM kiroku.subscriptions WHERE subscription_name='mondo-instrument-projection'")) < 5:
        assert time.monotonic() < deadline, "The worker did not replay the rewound checkpoint."
        time.sleep(0.1)
    assert sql("SELECT count(*) FROM mondo.instruments") == "5"
    assert created_events() == 5


if __name__ == "__main__":
    {
        "before-worker": before_worker,
        "after-worker": after_worker,
        "rewind-worker": rewind_worker,
        "after-restart": after_restart,
    }[sys.argv[1]]()
