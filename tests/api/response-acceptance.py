import concurrent.futures
import json
from pathlib import Path
import runpy
import subprocess
import sys
import threading

from instrument_acceptance import request, sql


invitations = runpy.run_path(Path(__file__).with_name("invitation-acceptance.py"))
authoring = invitations["authoring"]
call = invitations["call"]
command = invitations["command"]
eventually = invitations["eventually"]
opening = invitations["opening"]
OTHER = "MONDO_OTHER_TOKEN"
AGENT = "MONDO_AGENT_OTHER_TOKEN"
PRIVATE_ANSWER = "mondo-response-answer-redaction-69ac342f"


def new_instrument(key, definition=None):
    instrument = authoring["new_instrument"](key)
    if definition is None:
        invitations["publication"](instrument, 1)
    else:
        draft = call(instrument, "PUT", "draft", 200, key=f"{key}-draft", body=definition)
        score, follow, comment = draft["definition"]["questions"]
        follow["rule"] = {"kind": "condition", "when": {"kind": "atMost", "question": score["id"], "value": 8}}
        draft = call(instrument, "PUT", "draft", 200, key=f"{key}-path", body=draft["definition"])
        authoring["publish"](instrument, draft, 0, 201, key=f"{key}-publish")
    opening(instrument, voluntary=False)
    return instrument


def issue_person(instrument, key):
    member = invitations["invite"](instrument, key, ["other"])["members"][0]
    return member["invitation"]["invitationId"]


def issue_link(instrument, key, **settings):
    issued = call(instrument, "POST", "link-invitations", 201, key=key, body=settings)
    return issued["invitation"]["invitationId"], issued["link"]["token"]


def respond(method, target, status=None, *, suffix="", key=None, body=None, code=None, token=OTHER):
    invitation, link = target
    path = "/link/response" if link else f"/my/invitations/{invitation}/response"
    token = None if link else token
    if status is not None:
        return command(method, path + suffix, status, key=key, body=body, token=token, link=link, code=code)
    headers = {"Content-Type": "application/json", "Idempotency-Key": key}
    if link:
        headers["Mondo-Link"] = link
    return request(method, path + suffix, token=token, headers=headers, body=json.dumps(body))


def open_response(target, key, status=200, **extras):
    return respond("POST", target, status, key=key, body={"acknowledgedRevision": 1}, **extras)


def save(target, key, count, entries, status=200, **extras):
    return respond("PUT", target, status, suffix="/answers", key=key, body={"expectedSaveCount": count, "answers": entries}, **extras)


def submit(target, key, count, status=200, **extras):
    return respond("POST", target, status, suffix="/submit", key=key, body={"expectedSaveCount": count}, **extras)


def answer(question, kind, value):
    return {"question": question, "answer": {"kind": kind, "value": value}}


def assert_fact_count(response, count):
    assert sql(f"SELECT count(*) FROM mondo.fact_deliveries WHERE response_id='{response}'") == str(count)


def version(invitation):
    return sql(f"SELECT stream_version FROM kiroku.streams WHERE stream_name='invitation-{invitation}'")


def race(first, second):
    barrier = threading.Barrier(2)

    def start(operation):
        barrier.wait()
        return operation()

    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
        results = [pool.submit(start, operation) for operation in (first, second)]
        return [result.result() for result in results]


def interleave(stream, waiting, intervening):
    # The per-stream append waits before taking the global append lock. Hold
    # it after the HTTP precheck so the competing command can commit first.
    with subprocess.Popen(["psql", "-XAtq", "--set=ON_ERROR_STOP=1"],
                          stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True) as gate:
        gate.stdin.write(f"BEGIN; SELECT pg_backend_pid() FROM kiroku.streams WHERE stream_name='{stream}' FOR UPDATE;\n")
        gate.stdin.flush()
        holder = int(gate.stdout.readline())
        with concurrent.futures.ThreadPoolExecutor(max_workers=1) as pool:
            pending = pool.submit(waiting)
            try:
                eventually(lambda: sql(f"""
                    SELECT EXISTS (SELECT 1 FROM pg_stat_activity
                    WHERE datname=current_database() AND {holder} = ANY(pg_blocking_pids(pid)))
                """) == "t", "The request did not reach the per-stream append lock.", timeout=5)
                winner = intervening()
            finally:
                gate.communicate("ROLLBACK;\n", timeout=5)
            return pending.result(), winner


def invite_admission():
    instrument = new_instrument("private-form-admission")
    database_time = invitations["database_timestamp_in"]

    def issue(name, **dates):
        key = f"private-form-{name}"
        return issue_link(instrument, key, recipientReference=key, **dates)

    rotated = issue("rotation")
    revoked = issue("revocation")
    revoked_invitation = issue("revoked-invitation")
    for target in (rotated, revoked, revoked_invitation):
        assert command("GET", "/link/invitation", 200, token=None, link=target[1])["participation"] == "not_started"
    command("POST", f"/invitations/{rotated[0]}/links", 200, key="private-form-rotate", body={})
    command("POST", f"/invitations/{revoked[0]}/links/1/revoke", 200, key="private-form-revoke-link")
    command("POST", f"/invitations/{revoked_invitation[0]}/revoke", 200, key="private-form-revoke-invitation")

    def blocked_start(target, key):
        open_response(target, key, 404, code="link_not_found")
        assert not sql(f"SELECT response_id FROM mondo.response_identity WHERE invitation_id='{target[0]}'")

    for index, target in enumerate((rotated, revoked, revoked_invitation)):
        blocked_start(target, f"private-form-invalidated-start-{index}")

    soon, later = database_time("3 seconds"), database_time("1 minute")
    link_first = issue("link-first", deadline=later, expiresAt=soon)
    deadline_first = issue("deadline-first", deadline=soon, expiresAt=later)
    for index, target in enumerate((link_first, deadline_first)):
        opened = open_response(target, f"private-form-timed-open-{index}")
        boolean, single, scale, text = [question["questionId"] for question in opened["questions"]]
        saved = save(target, f"private-form-timed-save-{index}", 0, [
            answer(boolean, "boolean", True), {"question": single, "blank": True},
            answer(scale, "scale", 4), {"question": text, "blank": True},
        ])
        assert saved["nextQuestion"] is None
    eventually(lambda: sql(f"SELECT clock_timestamp() >= '{soon}'::timestamptz") == "t", "Private form expiry did not elapse.")
    assert sql(f"SELECT clock_timestamp() < '{later}'::timestamptz") == "t"
    for index, target in enumerate((link_first, deadline_first)):
        submit(target, f"private-form-timed-submit-{index}", 1, 404, code="link_not_found")
    assert not command("GET", f"/instruments/{instrument}/responses?revision=1", 200)["responses"]["edges"]
    assert sql(f"SELECT count(*) FROM mondo.response_state WHERE instrument_id='{instrument}' AND state='submitted'") == "0"

    closed = issue("closure")
    assert command("GET", "/link/invitation", 200, token=None, link=closed[1])["participation"] == "not_started"
    call(instrument, "POST", "close", 200, key="private-form-close")
    blocked_start(closed, "private-form-closed-start")


def prepare(directory):
    invite_admission()
    definition = {
        "consentText": "The owner reads this response.",
        "questions": [
            {"prompt": "Score", "domain": {"kind": "scale", "low": 1, "high": 10, "lowLabel": "Low", "highLabel": "High"}, "required": True},
            {"prompt": "Follow-up", "domain": {"kind": "text", "maxLength": 100}, "required": False},
            {"prompt": "Comment", "domain": {"kind": "text", "maxLength": 100}, "required": False},
        ],
    }
    instrument = new_instrument("response-paths", definition)
    invitation = issue_person(instrument, "response-paths-person")
    deadline = invitations["timestamp_in"](300)
    links = {
        name: issue_link(instrument, f"response-paths-{name}", deadline=deadline)
        for name in ("skip", "submit-race", "rotate", "decline-first", "decline-last", "revoke-first", "revoke-last")
    }
    agent = call(instrument, "POST", "invitations", 200, key="response-agent-invite", body={"subjects": [{"kind": "agent", "subject": "agent"}]})
    agent_id = agent["members"][0]["invitation"]["invitationId"]
    close = new_instrument("response-close", definition)
    closing = {name: issue_link(close, f"response-close-{name}") for name in ("opening", "in-progress", "submitted")}
    # Store fixture credentials outside the exported telemetry directory.
    (directory / "response-fixtures.json").write_text(json.dumps((instrument, invitation, links, agent_id, close, closing)))


def branching(target, preview):
    with concurrent.futures.ThreadPoolExecutor(max_workers=50) as pool:
        ids = set(pool.map(lambda n: open_response(target, f"response-concurrent-open-{n}")["responseId"], range(50)))
    assert len(ids) == 1
    response = ids.pop()
    invitation = target[0]
    assert sql(f"SELECT response_id FROM mondo.response_identity WHERE invitation_id='{invitation}'") == response
    assert command("GET", preview, 200, token=OTHER)["participation"] == "in_progress"
    document = respond("GET", target, 200)
    score, comment = [question["questionId"] for question in document["questions"]]
    follow = document["path"][1]["questionId"]
    problems = save(target, "response-atomic-rejection", 0, [answer(score, "scale", 14), answer(comment, "text", PRIVATE_ANSWER)], 422, code="answer_invalid")
    assert problems["errors"][0]["questionId"] == score and PRIVATE_ANSWER not in json.dumps(problems)
    assert respond("GET", target, 200) == document
    prefix = "response-branch"
    assert save(target, prefix + "-ask", 0, [answer(score, "scale", 6)])["nextQuestion"] == follow
    answered = save(target, prefix + "-answer", 1, [answer(follow, "text", PRIVATE_ANSWER), answer(comment, "text", "Second answer")])
    assert [question["answer"]["value"] for question in answered["questions"]] == [6, PRIVATE_ANSWER, "Second answer"]
    assert respond("GET", target, 200) == answered
    skipped = save(target, prefix + "-skip", 2, [answer(score, "scale", 9)])
    assert [question["questionId"] for question in skipped["questions"]] == [score, comment]
    reentered = save(target, prefix + "-reenter", 3, [answer(score, "scale", 6)])
    assert reentered["questions"][1]["answer"] is None and reentered["nextQuestion"] == follow
    blank = save(target, prefix + "-blank", 4, [{"question": follow, "blank": True}])
    assert blank["questions"][1]["blank"] and blank["nextQuestion"] is None
    save(target, prefix + "-submit-branch", 5, [answer(score, "scale", 9)])
    result = submit(target, prefix + "-submit", 6)
    assert result["state"] == "submitted" and result["path"][1]["asked"] is False
    assert [question["questionId"] for question in result["questions"]] == [score, comment]
    assert submit(target, prefix + "-replay", 6) == result
    assert_fact_count(response, 1)
    return response


def paused(directory):
    instrument, invitation, links, agent, close, closing = json.loads((directory / "response-fixtures.json").read_text())
    target = (invitation, None)
    preview = f"/my/invitations/{invitation}"
    before = version(invitation)
    assert command("GET", preview, 200, token=OTHER)["participation"] == "not_started"
    open_response(target, "response-delegated-denied", 404, token=AGENT, code="invitation_not_found")
    open_response((agent, None), "response-agent-open", 422, token=AGENT, code="run_reference_required")
    agent_document = respond("POST", (agent, None), 200, key="response-agent-open", token=AGENT,
                             body={"acknowledgedRevision": 1, "collectionMode": "conversation", "runReference": "fixture-run"})
    response = branching(target, preview)
    assert command("GET", preview, 200, token=OTHER)["participation"] == "submitted"
    assert version(invitation) == before
    assert sql(f"SELECT count(*) FROM mondo.responses WHERE instrument_id='{instrument}'") == "0"

    def start_link(candidate, key, points=9):
        opened = open_response(candidate, key + "-open")
        score = opened["questions"][0]["questionId"]
        saved = save(candidate, key + "-save", 0, [answer(score, "scale", points)])
        return opened["responseId"], score, saved

    skipped_id, _, skipped = start_link(links["skip"], "response-score-nine")
    assert skipped["path"][1]["asked"] is False
    assert submit(links["skip"], "response-score-nine-submit", 1)["state"] == "submitted"
    command("POST", f"/invitations/{links['skip'][0]}/links/1/revoke", 200, key="response-submitted-link-revoke")
    respond("GET", links["skip"], 404, code="link_not_found")
    assert sql(f"SELECT state FROM mondo.response_state WHERE response_id='{skipped_id}'") == "submitted"

    racing = links["submit-race"]
    racing_id, score, _ = start_link(racing, "response-save-submit")
    saving, submitting = race(
        lambda: save(racing, "response-race-save", 1, [answer(score, "scale", 6)], None),
        lambda: submit(racing, "response-race-submit", 1, None),
    )
    current = respond("GET", racing, 200)
    if current["state"] == "submitted":
        assert current["saveCount"] == 1 and submitting[0] == 200, (saving[0], submitting[0])
        assert (saving[0], saving[1]["code"]) in ((404, "link_not_found"), (409, "response_ended"))
    else:
        assert current["saveCount"] == 2 and saving[0] == 200, (saving[0], submitting[0])
        assert (submitting[0], submitting[1]["code"]) == (409, "response_changed")
        submit(racing, "response-race-submit-retry", 2)
    assert_fact_count(racing_id, 1)

    rotated = links["rotate"]
    rotated_id, score, _ = start_link(rotated, "response-rotate")
    _, replaced = interleave(
        f"response-{rotated_id}",
        lambda: save(rotated, "response-revoked-save", 1, [answer(score, "scale", 6)], 404, code="link_not_found"),
        lambda: command("POST", f"/invitations/{rotated[0]}/links", 200, key="response-link-replace", body={}),
    )
    fresh = replaced["link"]["token"]
    recovered = open_response((rotated[0], fresh), "response-rotate-resume")
    assert recovered["responseId"] == rotated_id and recovered["saveCount"] == 1

    def end(kind, candidate, suffix, status, code=None):
        if kind == "decline":
            command("POST", "/link/decline", status, key=f"response-decline-{suffix}", token=None, link=candidate[1], code=code)
        else:
            command("POST", f"/invitations/{candidate[0]}/revoke", status, key=f"response-revoke-{suffix}", code=code)

    expired = []
    for kind in ("decline", "revoke"):
        first = links[f"{kind}-first"]
        last = links[f"{kind}-last"]
        unfinished, _, _ = start_link(first, f"response-{kind}-first")
        completed, _, _ = start_link(last, f"response-{kind}-last")
        interleave(
            f"response-{unfinished}",
            lambda: submit(first, f"response-{kind}-blocked-submit", 1, 404, code="link_not_found"),
            lambda: end(kind, first, "before", 200),
        )
        interleave(
            f"invitation-{last[0]}",
            lambda: end(kind, last, "after", 404 if kind == "decline" else 409, "link_not_found" if kind == "decline" else "invitation_ended"),
            lambda: submit(last, f"response-{kind}-winning-submit", 1),
        )
        command("PUT", f"/invitations/{last[0]}/deadline", 409, key=f"response-{kind}-late-extension",
                body={"deadline": invitations["timestamp_in"](600)}, code="invitation_ended")
        command("POST", f"/invitations/{last[0]}/links", 409, key=f"response-{kind}-late-link", body={}, code="invitation_ended")
        assert_fact_count(unfinished, 0)
        assert_fact_count(completed, 1)
        assert respond("GET", last, 200)["state"] == "submitted"
        expired.append(unfinished)

    last = closing["submitted"]
    completed, _, _ = start_link(last, "response-close-last")
    submit(last, "response-close-winning-submit", 1)
    first = closing["in-progress"]
    unfinished, score, _ = start_link(first, "response-close-first")
    expired.append(unfinished)

    def close_against_open():
        raced, _ = race(
            lambda: open_response(closing["opening"], "response-close-raced-open", None),
            lambda: call(close, "POST", "close", 200, key="response-raced-close"),
        )
        assert raced[0] in (200, 404), raced[0]
        reservation = sql(f"SELECT response_id FROM mondo.response_identity WHERE invitation_id='{closing['opening'][0]}'")
        if reservation:
            statement = """
                SELECT membership.stream_version FROM kiroku.stream_events membership
                JOIN kiroku.streams original ON original.stream_id=membership.original_stream_id
                JOIN kiroku.events event USING (event_id)
                WHERE membership.stream_id=0
            """
            opened_at = sql(statement + f" AND original.stream_name='response-{reservation}' AND event.event_type='ResponseOpened'")
            closed_at = sql(statement + f" AND original.stream_name='instrument-{close}' AND event.event_type='InstrumentClosed'")
            assert int(opened_at) < int(closed_at)
        else:
            assert (raced[0], raced[1]["code"]) == (404, "link_not_found")

    interleave(
        f"response-{unfinished}",
        lambda: save(first, "response-closed-save", 1, [answer(score, "scale", 6)], 404, code="link_not_found"),
        close_against_open,
    )
    submit(first, "response-closed-submit", 1, 404, code="link_not_found")
    assert respond("GET", last, 200)["state"] == "submitted"
    assert_fact_count(completed, 1)

    deadline = invitations["timestamp_in"](3)
    expiry = invitations["timestamp_in"](60)
    first = issue_link(instrument, "response-deadline-first", deadline=deadline, expiresAt=expiry)
    last = issue_link(instrument, "response-deadline-last", deadline=deadline, expiresAt=expiry)
    unfinished, score, _ = start_link(first, "response-deadline-before")
    completed, _, _ = start_link(last, "response-deadline-submit")
    submit(last, "response-deadline-winning-submit", 1)
    interleave(
        f"response-{unfinished}",
        lambda: submit(first, "response-deadline-blocked-submit", 1, 404, code="link_not_found"),
        lambda: eventually(lambda: sql(f"SELECT clock_timestamp() >= '{deadline}'::timestamptz") == "t", "Fixture deadline did not elapse."),
    )
    save(first, "response-deadline-save", 1, [answer(score, "scale", 6)], 404, code="link_not_found")
    assert respond("GET", last, 200)["state"] == "submitted"
    assert_fact_count(completed, 1)
    expired.append(unfinished)
    (directory / "response-expected.json").write_text(json.dumps((response, skipped_id, agent_document["responseId"], expired)))


def replayed(directory, artifacts):
    response, skipped, agent, expired = json.loads((directory / "response-expected.json").read_text())
    eventually(lambda: sql(f"SELECT state FROM mondo.responses WHERE response_id='{response}'") == "submitted", "Response view did not catch up.")
    eventually(lambda: sql(f"SELECT run_reference FROM mondo.responses WHERE response_id='{agent}'") == "fixture-run", "Agent provenance did not project.")
    for identifier in expired:
        eventually(lambda: sql(f"SELECT state FROM mondo.responses WHERE response_id='{identifier}'") == "expired", "An unfinished response did not expire.")
        assert sql(f"SELECT count(*) FROM mondo.response_answers WHERE response_id='{identifier}'") == "0"
        assert sql(f"SELECT count(*) FROM mondo.response_path_steps WHERE response_id='{identifier}'") == "0"
    current_answers = sql(f"SELECT string_agg(answer->>'value', ',' ORDER BY answer->>'value') FROM mondo.response_answers WHERE response_id='{response}'")
    assert current_answers == "9,Second answer"
    assert sql(f"SELECT count(*) FROM mondo.response_path_steps WHERE response_id='{response}' AND NOT asked") == "1"
    probe = artifacts / "webhook.jsonl"

    def submitted_facts():
        return [row for line in probe.read_text().splitlines() if (row := json.loads(line))["fact"].get("responseId") in (response, skipped)]

    eventually(lambda: len(submitted_facts()) >= 2, "Signed response facts did not reach the receiver.")
    rows = submitted_facts()
    assert len(rows) == 2 and all(row["applied"] and row["status"] == 204 for row in rows)
    facts = {row["fact"]["responseId"]: row["fact"] for row in rows}
    assert facts[response]["subject"] == "other" and "subject" not in facts[skipped]
    assert all(not ({"answer", "answers", "path"} & fact.keys()) for fact in facts.values())


if __name__ == "__main__":
    {"prepare": prepare, "paused": paused, "replayed": replayed}[sys.argv[1]](*(Path(path) for path in sys.argv[2:]))
