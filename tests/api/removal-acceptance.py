import json
from pathlib import Path
import runpy
import sys

from instrument_acceptance import sql


results = runpy.run_path(Path(__file__).with_name("results-acceptance.py"))
setup = results["setup"]
call = results["call"]
command = results["command"]
complete = results["complete"]
answer = results["answer"]
issue_link = results["issue_link"]
issue_person = results["issue_person"]
read = results["read"]
respond = results["respond"]
open_for = results["open_for"]
save = results["save"]
submit = results["submit"]
visible = results["visible"]
eventually = results["eventually"]
ACTOR = "MONDO_ERASED_TOKEN"
OPERATOR = "MONDO_AGENT_OTHER_TOKEN"
TARGET = "fixture-removal-subject-d7e204"
MARKER = "Only the test fixture should ever hold this erasure answer 872136da."


def form(prompt):
    return {"consentText": "The owner reads your response.", "questions": [
        {"prompt": prompt, "domain": {"kind": "text", "maxLength": 200}, "required": True},
    ]}


def check_reference(instrument, identifier, reference):
    path = f"/responses/{identifier}"
    page = read(instrument, "responses", revision=1)["responses"]
    rows = [edge["node"] for edge in page["edges"] if edge["node"]["responseId"] == identifier]
    if reference is None:
        command("GET", path, 404, code="response_not_found")
        assert not rows
    else:
        assert command("GET", path, 200).get("recipientReference") == reference
        assert len(rows) == 1 and rows[0].get("recipientReference") == reference


def prepare(directory):
    instrument, authored = setup("removal-erasures", form("Feedback"))
    question = authored["questions"][0]["id"]
    request = {"subjects": [{"kind": "person", "subject": TARGET}]}
    invitation = call(instrument, "POST", "invitations", 200, key="erase-original-batch", body=request)["members"][0]["invitation"]["invitationId"]
    response = complete((invitation, None), "erase-subject-first", 1, [answer(question, "text", MARKER)], token=ACTOR)
    survivor_invitation = issue_link(instrument, "erase-surviving-link")
    survivor = complete(survivor_invitation, "erase-keep-second", 1, [answer(question, "text", "A surviving response")])
    link = issue_link(instrument, "erase-attributed-invite", recipientReference="erase-attributed-reference")
    attributed = complete(link, "erase-attributed-response", 1, [answer(question, "text", MARKER)])
    visible(instrument, 1, 3)
    check_reference(instrument, attributed, "erase-attributed-reference")
    assert read(instrument, "results")["responses"] == 3
    (directory / "link-erasure-fixture.json").write_text(json.dumps((link[0], attributed)))
    (directory / "erasure-fixture.json").write_text(json.dumps((instrument, invitation, response, survivor)))


def erase(directory):
    instrument, invitation, response, survivor = json.loads((directory / "erasure-fixture.json").read_text())
    target = {"kind": "person", "subject": TARGET}
    job = command("POST", "/operator/erasures", 202, token=OPERATOR, key="erase-subject-active", body=target)["removalId"]
    assert command("POST", "/operator/erasures", 202, token=OPERATOR, key="erase-subject-active", body=target)["removalId"] == job
    assert command("GET", f"/operator/removals/{job}", 200, token=OPERATOR)["state"] == "pending"
    command("GET", f"/operator/removals/{job}", 403, code="forbidden")
    command("GET", f"/responses/{response}", 404, code="response_not_found")
    command("GET", f"/responses/{survivor}", 200)
    link_invitation, attributed = json.loads((directory / "link-erasure-fixture.json").read_text())
    link_job = command("POST", "/operator/erasures", 202, token=OPERATOR, key="erase-attributed-active",
                       body={"invitationId": link_invitation})["removalId"]
    assert command("GET", f"/operator/removals/{link_job}", 200, token=OPERATOR)["state"] == "pending"
    check_reference(instrument, attributed, None)
    assert not sql(f"SELECT invitation_id FROM mondo.invitation_identity WHERE invitation_id='{link_invitation}'")
    (directory / "link-erasure-job").write_text(link_job)
    assert read(instrument, "results")["responses"] == 1
    assert read(instrument, "progress") == {"asked": 1, "started": 1, "submitted": 1, "visitorSubmissions": 0}
    assert not command("GET", "/my/invitations", 200, token=ACTOR)["edges"]
    respond("GET", (invitation, None), 404, token=ACTOR, code="invitation_not_found")
    respond("POST", (invitation, None), 404, token=ACTOR, key="erase-subject-first-open",
            body={"acknowledgedRevision": 1}, code="invitation_not_found")
    request = {"subjects": [{"kind": "person", "subject": TARGET}]}
    call(instrument, "POST", "invitations", 409, key="erase-original-batch", body=request, code="request_key_conflict")
    assert sql(f"SELECT count(*) FROM kiroku.streams WHERE stream_name IN ('invitation-{invitation}','response-{response}')") == "2"
    (directory / "erasure-job").write_text(job)


def finished(directory):
    instrument, invitation, response, survivor = json.loads((directory / "erasure-fixture.json").read_text())
    job = (directory / "erasure-job").read_text()
    link_invitation, attributed = json.loads((directory / "link-erasure-fixture.json").read_text())
    wait_complete((directory / "link-erasure-job").read_text())
    check_reference(instrument, attributed, None)
    assert sql(f"SELECT count(*) FROM kiroku.streams WHERE stream_name IN ('invitation-{link_invitation}','response-{attributed}')") == "0"
    path = f"/operator/removals/{job}"
    eventually(lambda: command("GET", path, 200, token=OPERATOR)["state"] == "complete", "The erasure job did not complete.")
    assert command("GET", path, 200, token=OPERATOR)["streamCount"] == 2
    assert sql(f"SELECT count(*) FROM kiroku.streams WHERE stream_name IN ('invitation-{invitation}','response-{response}')") == "0"
    assert sql(f"SELECT count(*) FROM mondo.command_receipts WHERE actor_subject='{TARGET}' OR resource_id IN ('{invitation}','{response}')") == "0"
    assert sql(f"SELECT count(*) FROM mondo.removal_streams WHERE removal_id='{job}'") == "0"
    assert command("GET", f"/responses/{survivor}", 200)["responseId"] == survivor
    assert read(instrument, "results")["responses"] == 1
    target = {"kind": "person", "subject": TARGET}
    assert command("POST", "/operator/erasures", 200, token=OPERATOR, key="erase-subject-no-target", body=target) == {"removed": 0}


def withdrawal_setup(directory):
    instrument, definition = setup("removal-withdrawals", form("Withdrawal feedback"))
    question = definition["questions"][0]["id"]
    targets = {}
    for name in ("success", "priority", "budget"):
        target = issue_link(instrument, f"withdrawal-{name}-invite", recipientReference=f"withdrawal-reference-{name}")
        response = complete(target, f"withdrawal-{name}", 1, [answer(question, "text", MARKER)])
        targets[name] = (target, response)
    visible(instrument, 1, 3)
    for name, (_, identifier) in targets.items():
        check_reference(instrument, identifier, f"withdrawal-reference-{name}")
    (directory / "withdrawal-fixtures.json").write_text(json.dumps((instrument, question, targets)))


def withdraw(target, key, expected=202):
    invitation, link = target
    route = "/link/response/withdraw" if link else f"/my/invitations/{invitation}/response/withdraw"
    return command("POST", route, expected, key=key, token=None if link else "MONDO_OTHER_TOKEN", link=link)["removalId"]


def withdrawal_paused(directory):
    instrument, question, targets = json.loads((directory / "withdrawal-fixtures.json").read_text())
    target, response = targets["success"]
    sql("""
        CREATE FUNCTION mondo.abort_withdrawal_fixture() RETURNS trigger LANGUAGE plpgsql AS
        $$ BEGIN RAISE EXCEPTION 'withdrawal fixture rollback'; END; $$;
        CREATE TRIGGER abort_withdrawal_fixture BEFORE INSERT ON mondo.removal_notices
        FOR EACH ROW EXECUTE FUNCTION mondo.abort_withdrawal_fixture();
    """)
    try:
        command("POST", "/link/response/withdraw", 503, key="withdrawal-success-request",
                token=None, link=target[1], code="dependency_unavailable")
        assert sql(f"SELECT state FROM mondo.response_state WHERE response_id='{response}'") == "submitted"
        assert not sql(f"SELECT removal_id FROM mondo.removal_streams WHERE target_id='{response}'")
        assert sql("SELECT count(*) FROM mondo.command_receipts WHERE request_key='withdrawal-success-request'") == "0"
        assert read(instrument, "results")["responses"] == 3
    finally:
        sql("DROP TRIGGER abort_withdrawal_fixture ON mondo.removal_notices; DROP FUNCTION mondo.abort_withdrawal_fixture()")
    job = withdraw(target, "withdrawal-success-request")
    assert withdraw(target, "withdrawal-success-request") == job
    assert command("GET", f"/operator/removals/{job}", 200, token=OPERATOR)["state"] == "pending"
    assert sql(f"SELECT count(*) FROM mondo.responses WHERE response_id='{response}'") == "1"
    assert read(instrument, "results")["responses"] == 2
    assert read(instrument, "progress") == {"asked": 3, "started": 2, "submitted": 2, "visitorSubmissions": 0}
    assert len(read(instrument, "responses")["responses"]["edges"]) == 2
    check_reference(instrument, response, None)
    respond("GET", target, 404, code="link_not_found")
    respond("POST", target, 404, key="withdrawal-success-open", body={"acknowledgedRevision": 1}, code="link_not_found")
    save(target, "withdrawal-success-save", 0, [answer(question, "text", MARKER)], 404, code="link_not_found")
    submit(target, "withdrawal-success-submit", 1, 404, code="link_not_found")
    assert command("GET", "/link/invitation", 200, token=None, link=target[1])["participation"] == "unavailable"
    assert sql(f"SELECT response_id IS NULL AND instrument_id IS NULL AND revision IS NULL FROM mondo.response_identity WHERE invitation_id='{target[0]}'") == "t"
    (directory / "withdrawal-job").write_text(job)


def wait_complete(job):
    eventually(lambda: command("GET", f"/operator/removals/{job}", 200, token=OPERATOR)["state"] == "complete", "The removal job did not complete.")


def withdrawal_finished(directory, artifacts):
    instrument, _, targets = json.loads((directory / "withdrawal-fixtures.json").read_text())
    target, response = targets["success"]
    job = (directory / "withdrawal-job").read_text()
    wait_complete(job)
    check_reference(instrument, response, None)

    def notices(identifier):
        return [row for line in (artifacts / "webhook.jsonl").read_text().splitlines()
                if (row := json.loads(line))["fact"]["type"] == "response.withdrawn" and row["fact"]["responseId"] == identifier]

    rows = notices(response)
    assert len(rows) == 1 and rows[0]["applied"]
    assert not {"answer", "answers", "path", "subject", "recipientReference"} & rows[0]["fact"].keys()
    assert sql(f"SELECT disposition FROM mondo.removal_notices WHERE removal_id='{job}'") == "delivered"
    respond("POST", target, 404, key="withdrawal-fresh-open", body={"acknowledgedRevision": 1}, code="link_not_found")

    failure = artifacts / "block-withdrawal"
    failure.touch()
    try:
        target, response = targets["priority"]
        job = withdraw(target, "withdrawal-priority-request")
        eventually(lambda: any(row["status"] == 503 for row in notices(response)), "The failing webhook was not attempted.")
        erasure = command("POST", "/operator/erasures", 202, token=OPERATOR, key="withdrawal-erasure-priority",
                          body={"invitationId": target[0]})["removalId"]
        wait_complete(job)
        wait_complete(erasure)
        assert sql(f"SELECT disposition FROM mondo.removal_notices WHERE removal_id='{job}'") == "erasure_priority"
        command("GET", "/link/invitation", 404, token=None, link=target[1], code="link_not_found")

        target, response = targets["budget"]
        job = withdraw(target, "withdrawal-budget-request")
        assert sql(f"SELECT round(extract(epoch FROM (notice.deliver_until-audit.started_at))) FROM mondo.removal_notices notice JOIN mondo.removal_audit audit USING (removal_id) WHERE removal_id='{job}'") == "60"
        eventually(lambda: any(row["status"] == 503 for row in notices(response)), "The budget fixture was never attempted.")
        sql(f"UPDATE mondo.removal_notices SET deliver_until=statement_timestamp() WHERE removal_id='{job}'")
        wait_complete(job)
        assert sql(f"SELECT disposition FROM mondo.removal_notices WHERE removal_id='{job}'") == "budget_exhausted"
        assert all(not row["applied"] for row in notices(response))
    finally:
        failure.unlink()


def withdrawal_without_webhook(directory):
    instrument, definition = setup("removal-withdrawal-without-webhook", form("Withdrawal feedback"))
    invitation = (issue_person(instrument, "withdrawal-without-webhook"), None)
    response = complete(invitation, "withdrawal-without-webhook", 1,
                        [answer(definition["questions"][0]["id"], "text", MARKER)])
    other, other_definition = setup("removal-withdrawal-other-instrument", form("Separate feedback"))
    other_invitation = (issue_person(other, "withdrawal-other-invitation"), None)
    survivor = complete(other_invitation, "withdrawal-other-response", 1,
                        [answer(other_definition["questions"][0]["id"], "text", "A response in another instrument")])
    visible(instrument, 1, 1)
    visible(other, 1, 1)
    job = withdraw(invitation, "withdrawal-without-webhook-request")
    command("GET", f"/responses/{response}", 404, code="response_not_found")
    assert read(instrument, "progress") == {"asked": 1, "started": 0, "submitted": 0, "visitorSubmissions": 0}
    wait_complete(job)
    assert command("GET", f"/responses/{survivor}", 200)["responseId"] == survivor
    assert sql(f"SELECT disposition FROM mondo.removal_notices WHERE removal_id='{job}'") == "disabled"
    assert sql(f"SELECT count(*) FROM kiroku.streams WHERE stream_name='invitation-{invitation[0]}'") == "1"
    assert sql(f"SELECT to_jsonb(reservation)-'invitation_id'='{{\"response_id\":null,\"instrument_id\":null,\"revision\":null}}'::jsonb FROM mondo.response_identity reservation WHERE invitation_id='{invitation[0]}'") == "t"
    erase = command("POST", "/operator/erasures", 202, token=OPERATOR, key="withdrawal-without-webhook-erase",
                    body={"kind": "person", "subject": "other"})["removalId"]
    wait_complete(erase)
    assert sql(f"SELECT count(*) FROM mondo.response_identity WHERE invitation_id='{invitation[0]}'") == "0"


def retention_setup(directory):
    instrument, definition = setup("removal-retention", form("Retention feedback"))
    question = definition["questions"][0]["id"]
    submitted = issue_link(instrument, "retention-submitted-invite", recipientReference="retention-submitted-reference")
    response = complete(submitted, "retention-submitted", 1, [answer(question, "text", MARKER)])
    unfinished = issue_link(instrument, "retention-unfinished-invite")
    working = open_for(unfinished, "retention-unfinished", 1)["responseId"]
    due = sql(f"SELECT retention_due_at FROM mondo.response_state WHERE response_id='{working}'")
    save(unfinished, "retention-unfinished-save", 0, [answer(question, "text", MARKER)])
    assert sql(f"SELECT retention_due_at FROM mondo.response_state WHERE response_id='{working}'") == due
    assert sql(f"SELECT retention_due_at=submitted_at+interval '2160 hours' FROM mondo.response_state WHERE response_id='{response}'") == "t"
    assert sql(f"SELECT retention_due_at=opened_at+interval '2160 hours' FROM mondo.response_state WHERE response_id='{working}'") == "t"
    assert sql(f"SELECT count(*) FROM mondo.timer_targets WHERE response_id IN ('{response}','{working}')") == "2"
    revoked = issue_link(instrument, "retention-expired-invite")
    expired = open_for(revoked, "retention-expired", 1)["responseId"]
    command("POST", f"/invitations/{revoked[0]}/revoke", 200, key="retention-expired-revoke")
    eventually(lambda: sql(f"SELECT state FROM mondo.response_state WHERE response_id='{expired}'") == "expired",
               "The revoked response did not expire.")
    assert sql(f"""
      SELECT response.retention_due_at=(event.data->>'changedAt')::timestamptz+interval '2160 hours'
      FROM mondo.response_state response
      JOIN kiroku.streams stream ON stream.stream_name='response-'||response.response_id
      JOIN kiroku.stream_events membership USING (stream_id)
      JOIN kiroku.events event USING (event_id)
      WHERE response.response_id='{expired}' AND event.event_type='ResponseExpired'
    """) == "t"
    current = issue_link(instrument, "retention-current-invite")
    survivor = complete(current, "retention-current", 1, [answer(question, "text", "Within retention")])
    visible(instrument, 1, 2)
    check_reference(instrument, response, "retention-submitted-reference")
    (directory / "retention-fixtures.json").write_text(json.dumps((instrument, question, submitted, response, unfinished, working, expired, survivor)))


def retention_paused(directory):
    instrument, question, submitted, response, unfinished, working, expired, survivor = json.loads((directory / "retention-fixtures.json").read_text())
    sql(f"UPDATE mondo.response_state SET retention_due_at=statement_timestamp() WHERE response_id IN ('{response}','{working}','{expired}')")
    assert read(instrument, "results")["responses"] == 1
    assert command("GET", f"/responses/{survivor}", 200)["responseId"] == survivor
    for target, identifier in ((submitted, response), (unfinished, working)):
        check_reference(instrument, identifier, None)
        respond("GET", target, 404, code="link_not_found")
        save(target, f"retention-expired-save-{identifier}", 1, [answer(question, "text", MARKER)], 404, code="link_not_found")
        submit(target, f"retention-expired-submit-{identifier}", 1, 404, code="link_not_found")


def retention_finished(directory):
    instrument, _, submitted, response, unfinished, working, expired, survivor = json.loads((directory / "retention-fixtures.json").read_text())
    streams = f"SELECT count(*) FROM kiroku.streams WHERE stream_name IN ('response-{response}','response-{working}','response-{expired}')"
    eventually(lambda: sql(streams) == "0", "Retention did not remove the three response histories.")
    eventually(lambda: sql("SELECT count(*) FROM mondo.removal_audit WHERE cause='retention' AND completed_at IS NOT NULL") == "3", "Retention did not finalize its audits.")
    check_reference(instrument, response, None)
    for target in (submitted, unfinished):
        assert command("GET", "/link/invitation", 200, token=None, link=target[1])["participation"] == "unavailable"
    assert command("GET", f"/responses/{survivor}", 200)["responseId"] == survivor
    assert read(instrument, "progress") == {"asked": 4, "started": 1, "submitted": 1, "visitorSubmissions": 0}


if __name__ == "__main__":
    {
        "prepare": prepare, "erase": erase, "finished": finished,
        "withdraw-prepare": withdrawal_setup, "withdraw-paused": withdrawal_paused, "withdraw-finished": withdrawal_finished,
        "withdraw-disabled": withdrawal_without_webhook,
        "retention-prepare": retention_setup, "retention-paused": retention_paused, "retention-finished": retention_finished,
    }[sys.argv[1]](*(Path(argument) for argument in sys.argv[2:]))
