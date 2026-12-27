import concurrent.futures
import datetime
import json
import runpy
import sys
import threading
import time
from pathlib import Path

from instrument_acceptance import request, sql


authoring = runpy.run_path(Path(__file__).with_name("authoring-acceptance.py"))
call = authoring["call"]
mock_definition = authoring["mock_definition"]
new_instrument = authoring["new_instrument"]
publish = authoring["publish"]


def publication(instrument, revision):
    definition = mock_definition() if revision == 1 else call(instrument, "GET", "draft", 200)["definition"]
    draft = call(instrument, "PUT", "draft", 200, key=f"{instrument}-draft-{revision}", body=definition)
    return publish(instrument, draft, revision - 1, 201, key=f"{instrument}-revision-{revision}")


def opening(instrument, voluntary=True):
    call(instrument, "PUT", "settings", 200, key=f"{instrument}-settings", body={"voluntary": voluntary, "retentionDays": 90})
    return call(instrument, "POST", "open", 200, key=f"{instrument}-open", body={})


def invite(instrument, key, subjects, status=200, code=None, deadline=None):
    body = {"subjects": [{"kind": "person", "subject": subject} for subject in subjects]}
    if deadline is not None:
        body["deadline"] = deadline
    return call(instrument, "POST", "invitations", status, key=key, body=body, code=code)


def verify_audience():
    instrument = new_instrument("audience-fixture")
    invite(instrument, "audience-draft", ["other"], 409, "instrument_not_open")
    publication(instrument, 1)
    opening(instrument)
    invite(instrument, "audience-duplicates", ["other", "other"], 400, "invalid_request")
    invite(instrument, "audience-cap", ["a", "b", "c", "d", "e", "f"], 413, "audience_too_large")

    initial = invite(instrument, "audience-initial", ["b", "other", "a"])["members"]
    repeated = invite(instrument, "audience-duplicate-key", ["a", "other", "b"])["members"]
    assert [member["disposition"] for member in initial] == ["created"] * 3, initial
    assert [member["disposition"] for member in repeated] == ["existing"] * 3, repeated
    assert [member["invitation"] for member in initial] == [member["invitation"] for member in repeated]
    assert all(member["invitation"]["revision"] == 1 and "state" not in member["invitation"] for member in repeated)
    assert initial == invite(instrument, "audience-initial", ["other", "b", "a"])["members"]

    with concurrent.futures.ThreadPoolExecutor(max_workers=50) as pool:
        outcomes = list(pool.map(lambda index: invite(instrument, f"audience-concurrent-{index}", ["race-subject"])["members"][0], range(50)))
    assert sum(member["disposition"] == "created" for member in outcomes) == 1, outcomes
    assert len({member["invitation"]["invitationId"] for member in outcomes}) == 1, outcomes
    target = outcomes[0]["invitation"]["invitationId"]
    assert sql(f"SELECT count(*) FROM kiroku.streams WHERE stream_name='invitation-{target}'") == "1"

    sql("""
        CREATE FUNCTION mondo.abort_audience() RETURNS trigger LANGUAGE plpgsql
        AS $$ BEGIN
          IF NEW.subject_ref IN ('partial-b', 'partial-c') THEN RAISE EXCEPTION 'fixture interruption'; END IF;
          RETURN NEW;
        END $$;
        CREATE TRIGGER abort_audience BEFORE INSERT ON mondo.invitation_identity
        FOR EACH ROW EXECUTE FUNCTION mondo.abort_audience();
    """)
    try:
        batch = ["partial-a", "partial-b", "partial-c"]
        partial = invite(instrument, "audience-interrupted", batch)["members"]
        assert [member["disposition"] for member in partial] == ["created", "unissued", "unissued"], partial
        assert all(member["problem"]["code"] == "dependency_unavailable" for member in partial[1:])
        invite(instrument, "audience-interrupted", batch + ["d"], 409, "request_key_conflict")
        invite(instrument, "audience-interrupted", batch, 409, "request_key_conflict", "2090-01-01T00:00:00Z")
        assert sql("SELECT count(*) FROM mondo.invitation_identity WHERE subject_ref LIKE 'partial-%'") == "1"
        publication(instrument, 2)
        sql("""
            CREATE OR REPLACE FUNCTION mondo.abort_audience() RETURNS trigger LANGUAGE plpgsql
            AS $$ BEGIN
              IF NEW.subject_ref = 'partial-c' THEN RAISE EXCEPTION 'last fixture member'; END IF;
              RETURN NEW;
            END $$;
        """)
        continued = invite(instrument, "audience-interrupted", batch)["members"]
        assert [member["disposition"] for member in continued] == ["created", "created", "unissued"], continued
        assert continued[0] == partial[0] and continued[1]["invitation"]["revision"] == 2
    finally:
        sql("DROP TRIGGER abort_audience ON mondo.invitation_identity; DROP FUNCTION mondo.abort_audience()")

    race = threading.Barrier(2)

    def close():
        race.wait()
        call(instrument, "POST", "close", 200, key="audience-close")

    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
        closing = pool.submit(close)
        race.wait()
        resumed = invite(instrument, "audience-interrupted", batch)["members"]
        closing.result()
    assert resumed[:2] == continued[:2]
    if resumed[2]["disposition"] == "created":
        last = resumed[2]["invitation"]
        assert last["revision"] == 2
        position = """
          SELECT membership.stream_version FROM kiroku.stream_events membership
          JOIN kiroku.streams original ON original.stream_id=membership.original_stream_id
          JOIN kiroku.events event USING (event_id)
          WHERE membership.stream_id=0
        """
        last_position = sql(position + f" AND original.stream_name='invitation-{last['invitationId']}' AND event.event_type='SubjectInvited'")
        close_position = sql(position + f" AND original.stream_name='instrument-{instrument}' AND event.event_type='InstrumentClosed'")
        assert int(last_position) < int(close_position)
    else:
        assert resumed[2]["problem"]["code"] == "instrument_not_open"
        assert sql("SELECT count(*) FROM mondo.invitation_identity WHERE subject_ref='partial-c'") == "0"
    invite(instrument, "audience-closed", ["another-subject"], 409, "instrument_not_open")
    assert invite(instrument, "audience-interrupted", batch)["members"] == resumed



def command(method, path, status, *, key=None, body=None, token="MONDO_OWNER_TOKEN", link=None, code=None):
    headers = {"Content-Type": "application/json"}
    if key:
        headers["Idempotency-Key"] = key
    if link is not None:
        headers["Mondo-Link"] = link
    actual, result = request(method, path, token=token, headers=headers, body=json.dumps(body) if body is not None else None)
    assert actual == status, (method, path, status, actual, result.get("code"))
    if code is not None:
        assert result["code"] == code, result.get("code")
    return result


def timestamp_in(seconds):
    return (datetime.datetime.now(datetime.timezone.utc) + datetime.timedelta(seconds=seconds)).isoformat()


def database_timestamp_in(interval):
    return datetime.datetime.fromisoformat(sql(f"SELECT clock_timestamp() + interval '{interval}'")).isoformat()


def eventually(predicate, label, timeout=15):
    stop = time.monotonic() + timeout
    while not predicate():
        assert time.monotonic() < stop, label
        time.sleep(0.15)


def verify_form_shell():
    def get(path):
        return request("GET", path, token=None, raw_response=True, include_headers=True)
    status, page, headers = get("/link/form")
    query_status, query_page, query_headers = get("/link/form?instrumentId=ignored&recipientReference=ignored")
    assert status == query_status == 200 and page == query_page
    assert b"JavaScript is required" in page
    for actual in (headers, query_headers):
        assert actual["content-type"] == "text/html;charset=utf-8"
        assert actual["cache-control"] == "no-store"
        assert actual["referrer-policy"] == "no-referrer"
        assert actual["x-content-type-options"] == "nosniff"
        policy = actual["content-security-policy"]
        for directive in ("default-src 'none'", "connect-src 'self'", "frame-ancestors 'none'", "base-uri 'none'", "form-action 'none'", "script-src 'sha256-", "style-src 'sha256-"):
            assert directive in policy
        assert "set-cookie" not in actual


def verify_link_lifetime():
    instrument = new_instrument("link-lifetime")
    publication(instrument, 1)
    opening(instrument, voluntary=False)
    before = sql("SELECT clock_timestamp()")
    default = call(instrument, "POST", "link-invitations", 201, key="link-lifetime-default",
                   body={"recipientReference": "link-lifetime-default"})
    after = sql("SELECT clock_timestamp()")
    expiry = default["link"]["expiresAt"]
    assert sql(f"""SELECT '{expiry}'::timestamptz BETWEEN
        '{before}'::timestamptz + interval '720 hours' AND '{after}'::timestamptz + interval '720 hours'""") == "t"

    earlier = database_timestamp_in("2 hours")
    later = database_timestamp_in("3 hours")
    call(instrument, "PUT", "deadline", 200, key="link-lifetime-instrument-deadline", body={"deadline": later})
    for name, settings, actual in (
        ("inherited", {}, later),
        ("explicit", {"deadline": earlier}, earlier),
        ("link-first", {"deadline": later, "expiresAt": earlier}, earlier),
        ("deadline-first", {"deadline": earlier, "expiresAt": later}, later),
    ):
        key = f"link-lifetime-{name}"
        item = call(instrument, "POST", "link-invitations", 201, key=key, body={"recipientReference": key, **settings})
        got_expiry = item["link"]["expiresAt"]
        got_deadline = item["invitation"]["deadline"]
        deadline = settings.get("deadline", later)
        assert sql(f"SELECT '{got_expiry}'::timestamptz = '{actual}'::timestamptz AND '{got_deadline}'::timestamptz = '{deadline}'::timestamptz") == "t"
    for name, interval in (("past", "-1 hour"), ("over-limit", "181 days")):
        expiry = database_timestamp_in(interval)
        key = f"link-lifetime-{name}"
        call(instrument, "POST", "link-invitations", 422, key=key,
             body={"recipientReference": key, "expiresAt": expiry}, code="invalid_deadline")


def verify_links(directory):
    instrument = new_instrument("link-fixture")
    publication(instrument, 1)
    opening(instrument, voluntary=False)
    body = {"recipientReference": "fixture-link-recipient"}
    issued = call(instrument, "POST", "link-invitations", 201, key="link-first", body=body)
    raw = issued["link"]["token"]
    invitation = issued["invitation"]["invitationId"]
    assert len(raw) == 43, "Link must contain 32 base64url-encoded random bytes."
    replay = call(instrument, "POST", "link-invitations", 201, key="link-first", body=body)
    assert replay["invitation"] == issued["invitation"] and replay["link"]["token"] is None
    duplicate = call(instrument, "POST", "link-invitations", 201, key="link-duplicate-recipient", body=body)
    assert duplicate["invitation"] == issued["invitation"] and duplicate["link"] is None

    inspect = command("GET", "/link/invitation", 200, token=None, link=raw)
    assert inspect["invitation"]["invitationId"] == invitation and inspect["title"] == "Workshop"

    def missing(credential):
        headers = {} if credential is None else {"Mondo-Link": credential}
        return request("GET", "/link/invitation", token=None, headers=headers, raw_response=True)

    unknown = missing("A" * 43)
    assert unknown[0] == 404 and json.loads(unknown[1])["code"] == "link_not_found"
    assert unknown == missing(None) == missing("bad") == missing("é" * 43)

    def replace(index):
        return command("POST", f"/invitations/{invitation}/links", 200, key="link-replace-concurrent", body={})

    with concurrent.futures.ThreadPoolExecutor(max_workers=12) as pool:
        replacements = list(pool.map(replace, range(12)))
    tokens = [item["link"]["token"] for item in replacements if item["link"]["token"] is not None]
    assert len(tokens) == 1, "Only the request that committed the link may see its token."
    current = tokens[0]
    assert {item["link"]["number"] for item in replacements} == {2}
    assert unknown == missing(raw)
    command("POST", "/link/decline", 404, key="stale-decline", token=None, link=raw, code="link_not_found")
    assert sql(f"SELECT count(*) FROM mondo.invitation_links WHERE invitation_id='{invitation}' AND revoked_at IS NULL") == "1"

    command("POST", f"/invitations/{invitation}/links/2/revoke", 200, key="link-revoke")
    assert unknown == missing(current)
    following = command("POST", f"/invitations/{invitation}/links", 200, key="link-after-revoke", body={})["link"]
    assert following["number"] == 3
    command("POST", f"/invitations/{invitation}/revoke", 200, key="link-revoke-invitation")
    assert unknown == missing(following["token"])

    passive = call(instrument, "POST", "link-invitations", 201, key="link-expiry", body={"expiresAt": timestamp_in(2)})["link"]["token"]
    eventually(lambda: missing(passive) == unknown, "Expired link refusal differed from an unknown link.")
    call(instrument, "POST", "link-invitations", 422, key="link-max-expiry", body={"expiresAt": timestamp_in(181 * 86400)}, code="invalid_deadline")

    voluntary = new_instrument("link-voluntary")
    publication(voluntary, 1)
    opening(voluntary)
    offered = call(voluntary, "POST", "link-invitations", 201, key="voluntary-link", body={})
    voluntary_id = offered["invitation"]["invitationId"]
    voluntary_token = offered["link"]["token"]
    assert "state" not in offered["invitation"]
    path = f"/invitations/{voluntary_id}/links"
    before = command("POST", path, 409, key="voluntary-replace-before", body={}, code="link_replacement_unavailable")
    command("POST", "/link/decline", 200, key="voluntary-decline", token=None, link=voluntary_token)
    assert unknown == missing(voluntary_token)
    after = command("POST", path, 409, key="voluntary-replace-after", body={}, code="link_replacement_unavailable")
    assert before == after
    command("POST", f"/invitations/{voluntary_id}/revoke", 200, key="voluntary-hidden-revoke")

    all_tokens = [raw, current, following["token"], passive, voluntary_token]
    eventually(lambda: b"GET /link/invitation" in (directory / "server.otlp").read_bytes(), "Trace collector has no link exchange.")
    private_surfaces = b"".join((directory / file).read_bytes() for file in ("server.log", "server.otlp", "worker.otlp"))
    assert all(token.encode() not in private_surfaces for token in all_tokens), "A link token escaped into logs or spans."


def verify_timers_and_views(directory):
    instrument = new_instrument("invitation-timer-fixture")
    publication(instrument, 1)
    opening(instrument, voluntary=False)
    expiring = invite(instrument, "timer-due", ["timer-subject"], deadline=timestamp_in(2))["members"][0]["invitation"]["invitationId"]
    eventually(lambda: sql(f"SELECT state FROM mondo.invitation_identity WHERE invitation_id='{expiring}'") == "expired", "Deadline timer failed.")
    eventually(lambda: sql(f"SELECT count(*) FROM mondo.timer_targets WHERE invitation_id='{expiring}'") == "0", "Timer target was retained.")
    eventually(lambda: sql("SELECT count(*) FROM keiro.keiro_timers WHERE status='fired' AND fired_event_id=timer_id") != "0", "Opaque firing acknowledgement is missing.")

    extended = invite(instrument, "timer-extension", ["timer-extended-subject"], deadline=timestamp_in(2.5))["members"][0]["invitation"]["invitationId"]
    command("PUT", f"/invitations/{extended}/deadline", 200, key="timer-extend", body={"deadline": timestamp_in(60)})
    eventually(lambda: sql(f"SELECT count(*) FROM mondo.timer_targets WHERE invitation_id='{extended}'") == "1", "Stale timer did not retire.")
    assert sql(f"SELECT state FROM mondo.invitation_identity WHERE invitation_id='{extended}'") == "issued"

    invitations = invite(instrument, "timer-close-candidates", ["other", "unrelated-subject"])["members"]
    other = next(member["invitation"]["invitationId"] for member in invitations if member["subject"]["subject"] == "other")
    page = command("GET", "/my/invitations?first=50", 200, token="MONDO_OTHER_TOKEN")
    ids = {edge["node"]["invitation"]["invitationId"] for edge in page["edges"]}
    assert other in ids and extended not in ids, ids
    command("GET", "/my/invitations?first=2&last=1", 400, token="MONDO_OTHER_TOKEN")
    command("POST", f"/my/invitations/{other}/decline", 200, key="timer-declined", token="MONDO_OTHER_TOKEN")
    repeated = invite(instrument, "timer-repeat-terminal", ["other"])["members"][0]
    assert repeated["disposition"] == "existing" and repeated["invitation"]["invitationId"] == other
    call(instrument, "POST", "close", 200, key="timer-close")
    eventually(lambda: sql(f"SELECT state FROM mondo.invitation_identity WHERE invitation_id='{extended}'") == "expired", "Close subscription failed.")
    assert sql(f"SELECT state FROM mondo.invitation_identity WHERE invitation_id='{other}'") == "declined"
    call(instrument, "POST", "close", 200, key="timer-close-again")

    voluntary = new_instrument("invitation-voluntary-timer")
    publication(voluntary, 1)
    opening(voluntary)
    private = invite(voluntary, "timer-private-due", ["privacy-fixture-subject"], deadline=timestamp_in(2))["members"][0]["invitation"]["invitationId"]
    shared = invite(instrument, "timer-closed", ["closed-subject"], 409, "instrument_not_open")
    assert shared["code"] == "instrument_not_open"
    log = directory / "webhook.jsonl"

    def facts():
        return [json.loads(line)["fact"] for line in log.read_text().splitlines() if line]

    def matching(kind, *, instrument_id=None, invitation=None):
        return [row for row in facts() if row["type"] == kind and (instrument_id is None or row["instrumentId"] == instrument_id) and (invitation is None or row.get("invitationId") == invitation)]

    eventually(lambda: len(matching("invitation.expired", instrument_id=voluntary)) == 1, "Redacted voluntary expiry fact is missing.")
    voluntarily_expired = matching("invitation.expired", instrument_id=voluntary)[0]
    private_golden = json.loads(Path("tests/contracts/invitation-expired-voluntary-v1.json").read_bytes())
    assert set(voluntarily_expired) == set(private_golden)
    private_issued = matching("invitation.issued", instrument_id=voluntary, invitation=private)
    assert len(private_issued) == 1 and private_issued[0]["subject"] == "privacy-fixture-subject"
    assert "deadline" not in private_issued[0]
    assert len(matching("invitation.expired", invitation=expiring)) == 1
    normal_golden = json.loads(Path("tests/contracts/invitation-expired-v1.json").read_bytes())
    assert set(matching("invitation.expired", invitation=expiring)[0]) == set(normal_golden)
    assert len(matching("invitation.expired", invitation=extended)) == 1
    assert not matching("invitation.expired", invitation=other)
    assert len([row for row in matching("invitation.revoked") if row.get("invitationId")]) == 1
    assert sql("SELECT count(*) FROM keiro.keiro_outbox WHERE convert_from(payload_bytes,'UTF8') LIKE '%privacy-fixture-subject%'") == "0"

    # Force tied page keys in the isolated query view to test its unique
    # secondary ordering independently of timers and the append clock.
    sql("UPDATE mondo.invitations SET issued_at='2026-12-01T00:00:00Z' WHERE subject_ref='other' AND subject_kind='person'")
    ids = sql("SELECT invitation_id FROM mondo.invitations WHERE subject_ref='other' AND subject_kind='person' ORDER BY issued_at DESC, invitation_id DESC")
    assert len(ids.splitlines()) >= 2
    (directory / "invitation-page-ids").write_text(ids + "\n")


if __name__ == "__main__":
    directory = Path(sys.argv[1])
    verify_audience()
    verify_form_shell()
    verify_link_lifetime()
    verify_links(directory)
    verify_timers_and_views(directory)
