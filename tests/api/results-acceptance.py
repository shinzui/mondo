import copy
import concurrent.futures
import json
from pathlib import Path
import runpy
import sys
import threading
from urllib.parse import urlencode

from instrument_acceptance import sql


responses = runpy.run_path(Path(__file__).with_name("response-acceptance.py"))
invitations = responses["invitations"]
call = responses["call"]
command = responses["command"]
eventually = responses["eventually"]
issue_person = responses["issue_person"]
issue_link = responses["issue_link"]
respond = responses["respond"]
answer = responses["answer"]
save = responses["save"]
submit = responses["submit"]
OTHER = "MONDO_OTHER_TOKEN"
OWNER = "MONDO_OWNER_TOKEN"
DELEGATED = "MONDO_AGENT_OWNER_TOKEN"
DIRECT = "MONDO_AGENT_DIRECT_TOKEN"


def read(instrument, route, status=200, *, token=OWNER, code=None, **query):
    suffix = "?" + urlencode(query) if query else ""
    return command("GET", f"/instruments/{instrument}/{route}{suffix}", status, token=token, code=code)


def publish(instrument, key, definition, current):
    draft = call(instrument, "PUT", "draft", 200, key=key + "-draft", body=definition)
    published = responses["authoring"]["publish"](instrument, draft, current, 201, key=key + "-publish")
    return published["definition"]


def setup(key, definition, *, minimum=1, voluntary=False):
    instrument = responses["authoring"]["new_instrument"](key)
    authored = publish(instrument, key, definition, 0)
    call(instrument, "PUT", "settings", 200, key=key + "-settings",
         body={"retentionDays": 90, "voluntary": voluntary, "minimumGroupSize": minimum})
    call(instrument, "POST", "open", 200, key=key + "-open", body={})
    return instrument, authored


def open_for(target, key, revision, token=OTHER):
    body = {"acknowledgedRevision": revision}
    if token in (DELEGATED, DIRECT):
        body["runReference"] = "results-fixture-run"
    return respond("POST", target, 200, key=key + "-open", body=body, token=token)


def complete(target, key, revision, answers, token=OTHER, reviewed=None):
    response = open_for(target, key, revision, token)
    save(target, key + "-save", 0, answers, token=token)
    if reviewed is not None:
        reviewed(response["responseId"])
    submit(target, key + "-submit", 1, token=token)
    return response["responseId"]


def visible(instrument, revision, count):
    eventually(lambda: sql(f"""
      SELECT count(*) FROM mondo.responses
      WHERE instrument_id='{instrument}' AND revision={revision} AND state='submitted'
    """) == str(count), "The response projection did not catch up to its fixture.")


def nodes(connection):
    return [edge["node"] for edge in connection["edges"]]


def recipient_references():
    instrument, definition = setup("results-recipient-references", {"consentText": "The owner reads your response.", "questions": [
        {"prompt": "Would you recommend it?", "domain": {"kind": "yesNo"}, "required": True},
    ]})
    question = definition["questions"][0]["id"]
    references = ["results-cancellation-first", "results-cancellation-second"]
    targets = [issue_link(instrument, reference, recipientReference=reference) for reference in references]
    draft = open_for(targets[0], "results-reference-pending", 1)
    command("GET", f"/responses/{draft['responseId']}", 404, code="response_not_found")
    expected = {}
    for index in (1, 0):
        reference = references[index]
        entry = answer(question, "boolean", index == 0)
        identifier = complete(targets[index], reference + "-response", 1, [entry])
        expected[identifier] = (reference, entry["answer"])
    visible(instrument, 1, 2)

    def check(row):
        reference, entry = expected[row["responseId"]]
        assert row.get("recipientReference") == reference
        assert row["respondentKind"] == "link-holder" and row["subject"] is None
        assert row["answers"] == {question: entry}

    for identifier in expected:
        check(command("GET", f"/responses/{identifier}", 200))
        command("GET", f"/responses/{identifier}", 404, token=OTHER, code="response_not_found")
    first = read(instrument, "responses", revision=1, first=1)["responses"]
    second = read(instrument, "responses", revision=1, first=1, after=first["pageInfo"]["endCursor"])["responses"]
    assert len(first["edges"]) == len(second["edges"]) == 1
    assert {row["responseId"] for row in nodes(first) + nodes(second)} == expected.keys()
    for row in nodes(first) + nodes(second):
        check(row)


def threshold(directory):
    recipient_references()
    definition = {"consentText": "The owner reads your response.", "questions": [
        {"prompt": "Recommendation", "domain": {"kind": "yesNo"}, "required": True},
        {"prompt": "Comment", "domain": {"kind": "text", "maxLength": 100}, "required": False},
        {"prompt": "Quantity", "domain": {"kind": "number", "low": 0, "high": 100}, "required": False},
        {"prompt": "Date", "domain": {"kind": "date", "low": "2026-01-01", "high": "2026-12-31"}, "required": False},
    ]}
    instrument, authored = setup("results-threshold", definition, minimum=5)
    choice, comment, quantity, date = [question["id"] for question in authored["questions"]]

    def enter(revision, index, boolean, include_text=True, extra=None, reviewed=None):
        key = f"results-threshold-{revision}-{index}"
        target = issue_link(instrument, key + "-invite")
        entries = [answer(choice, "boolean", boolean), answer(quantity, "number", index), answer(date, "date", f"2026-12-0{index}")]
        if include_text:
            entries.append(answer(comment, "text", "More practice time"))
        if extra:
            entries.append(answer(extra, "boolean", False))
        return complete(target, key, revision, entries, reviewed=reviewed)

    first = [enter(1, index, True) for index in range(1, 4)]
    visible(instrument, 1, 3)
    results = read(instrument, "results", revision=1)
    assert results["withheld"] and "responses" not in results and not results["questions"]["edges"]
    program = read(instrument, "responses", revision=1, token=DELEGATED)
    assert program["withheld"] and not program["responses"]["edges"]
    text_route = f"results/questions/{comment}/answers"
    text = read(instrument, text_route, revision=1)
    assert text["withheld"] and not text["answers"]["edges"] and "totalCount" not in text["answers"]
    assert command("GET", f"/responses/{first[0]}", 200)["revision"] == 1

    first.append(enter(1, 4, True))
    visible(instrument, 1, 4)
    saved = concurrent.futures.Future()
    continue_submission = threading.Event()

    def hold_before_submit(response):
        saved.set_result(response)
        assert continue_submission.wait(10)

    with concurrent.futures.ThreadPoolExecutor(max_workers=1) as pool:
        writing = pool.submit(enter, 1, 5, True, reviewed=hold_before_submit)
        try:
            candidate = saved.result(timeout=10)
            eventually(lambda: sql(f"SELECT projected_save_count FROM mondo.responses WHERE response_id='{candidate}'") == "1", "The saved draft did not project.")
            for _ in range(3):
                assert read(instrument, "results", revision=1)["withheld"]
                assert read(instrument, "responses", revision=1)["withheld"]
                command("GET", f"/responses/{candidate}", 404, code="response_not_found")
        finally:
            continue_submission.set()
        first.append(writing.result())
    visible(instrument, 1, 5)
    results = read(instrument, "results", revision=1)
    by_id = {row["questionId"]: row["metrics"] for row in nodes(results["questions"])}
    assert results["responses"] == 5 and results["throughPosition"] > 0
    assert by_id[choice]["counts"] == [{"count": 0, "value": False}, {"count": 5, "value": True}]
    assert by_id[quantity]["summary"] == {"minimum": 1, "maximum": 5, "mean": 3}
    assert by_id[date]["summary"] == {"earliest": "2026-12-01", "latest": "2026-12-05"}
    assert len(nodes(read(instrument, text_route, revision=1)["answers"])) == 5

    amended = copy.deepcopy(authored)
    amended["questions"][0]["prompt"] = "Would you take it again?"
    amended["questions"].append({"prompt": "New question", "domain": {"kind": "yesNo"}, "required": False})
    revised = publish(instrument, "results-second-revision", amended, 1)
    added = revised["questions"][-1]["id"]
    second = [enter(2, index, index != 5, include_text=index != 5, extra=added) for index in range(1, 6)]
    visible(instrument, 2, 5)
    split = read(instrument, "results", revision=2)
    by_id = {row["questionId"]: row for row in nodes(split["questions"])}
    assert "responses" not in split and not split["withheld"]
    assert by_id[choice]["withheld"] and "metrics" not in by_id[choice]
    assert by_id[comment]["withheld"] and "metrics" not in by_id[comment]
    small = read(instrument, text_route, revision=2, first=1)
    assert small["withheld"] and small["answers"]["edges"] == [] and "totalCount" not in small["answers"]
    combined = read(instrument, "results")
    by_id = {row["questionId"]: row for row in nodes(combined["questions"])}
    assert by_id[choice]["prompt"] == "Would you take it again?" and by_id[choice]["withheld"]
    assert by_id[added]["metrics"]["answered"] == 5 and by_id[added]["metrics"]["skipped"] == 0
    assert command("GET", f"/responses/{first[0]}", 200)["definition"]["questions"][0]["prompt"] == "Recommendation"

    program = read(instrument, "responses", first=1, token=DELEGATED)
    assert program["revision"] == 2 and not program["withheld"]
    cursor = program["responses"]["pageInfo"]["endCursor"]
    assert cursor and program["responses"]["pageInfo"]["hasNextPage"]
    publish(instrument, "results-third-revision", revised, 2)
    read(instrument, "responses", 400, after=cursor, first=1, token=DELEGATED, code="invalid_cursor")
    read(instrument, "responses", 400, revision=1, after=cursor, first=1, token=DELEGATED, code="invalid_cursor")
    continued = read(instrument, "responses", revision=2, after=cursor, first=1, token=DELEGATED)
    assert continued["revision"] == 2 and continued["responses"]["edges"][0]["node"]["responseId"] in second
    read(instrument, "responses", 404, revision=2, token=DIRECT, code="instrument_not_found")
    for route in ("progress", "invitations", "results", text_route, "responses"):
        read(instrument, route, 404, token=OTHER, code="instrument_not_found")

    sql(f"UPDATE mondo.responses SET submitted_at='2026-12-16T01:00:00Z' WHERE instrument_id='{instrument}' AND revision=2")
    (directory / "results-page-ids").write_text("\n".join([instrument] + sorted(second, reverse=True)))


def progress_setup(directory):
    definition = {"consentText": "Participation and answers may be attributed.", "questions": [
        {"prompt": "Ready?", "domain": {"kind": "yesNo"}, "required": True},
    ]}
    fixed, authored = setup("results-fixed-progress", definition)
    people = {"other": issue_person(fixed, "results-fixed-invite")}
    issued = call(fixed, "POST", "invitations", 200, key="results-progress-people",
                  body={"subjects": [{"kind": "person", "subject": "owner"}, {"kind": "agent", "subject": "agent"}]})
    for member in issued["members"]:
        people[member["subject"]["subject"]] = member["invitation"]["invitationId"]
    voluntary, offered = setup("results-voluntary-progress", definition, minimum=3, voluntary=True)
    hidden = invitations["invite"](voluntary, "results-voluntary-hidden", ["owner"])["members"][0]["invitation"]["invitationId"]
    first = issue_person(voluntary, "results-voluntary-person")
    linked = [issue_link(voluntary, f"results-voluntary-link-{index}") for index in (1, 2)]
    question = offered["questions"][0]["id"]
    for index, target in enumerate([(first, None), *linked]):
        complete(target, f"results-voluntary-response-{index}", 1, [answer(question, "boolean", True)])
    totals = read(voluntary, "progress")
    assert totals == {"submitted": 3, "visitorSubmissions": 0}
    listed = read(voluntary, "invitations", first=10)
    assert len(nodes(listed)) == 3 and all(row["invitationId"] != hidden for row in nodes(listed))
    assert "totalCount" not in listed and not listed["pageInfo"]["hasNextPage"]
    (directory / "results-progress.json").write_text(json.dumps((fixed, people, authored["questions"][0]["id"])))

    branch, *_ = json.loads((directory / "response-fixtures.json").read_text())
    draft = call(branch, "GET", "revisions/1", 200)["definition"]
    score, follow, _ = [question["id"] for question in draft["questions"]]
    target = issue_link(branch, "results-blank-follow-up-invite")
    open_for(target, "results-blank-follow-up", 1)
    save(target, "results-blank-follow-up-save", 0, [answer(score, "scale", 6), {"question": follow, "blank": True}])
    submitted = submit(target, "results-blank-follow-up-submit", 1)["responseId"]
    eventually(lambda: sql(f"SELECT state FROM mondo.responses WHERE response_id='{submitted}'") == "submitted", "The branch response did not project.")
    rows = {row["questionId"]: row for row in nodes(read(branch, "results", revision=1)["questions"])}
    assert rows[follow]["metrics"]["blank"] >= 1 and rows[follow]["metrics"]["skipped"] >= 1


def paused_progress(directory):
    instrument, people, question = json.loads((directory / "results-progress.json").read_text())
    own = (people["other"], None)
    opened = (people["agent"], None)
    command("GET", f"/my/invitations/{people['owner']}", 200)
    open_for(opened, "results-progress-started", 1, token=DELEGATED)
    response = complete(own, "results-progress-completed", 1, [answer(question, "boolean", True)])
    assert read(instrument, "progress") == {"asked": 3, "started": 2, "submitted": 1, "visitorSubmissions": 0}
    rows = nodes(read(instrument, "invitations"))
    assert {row["participation"] for row in rows} == {"submitted", "in_progress", "not_started"}
    assert {row["invitationState"] for row in rows} == {"issued"}
    assert read(instrument, "results")["withheld"]
    command("POST", f"/invitations/{opened[0]}/revoke", 200, key="results-expire-opened")
    (directory / "results-submitted-id").write_text(response)


def replayed_progress(directory):
    instrument, _, _ = json.loads((directory / "results-progress.json").read_text())
    visible(instrument, 1, 1)
    eventually(lambda: any(row["participation"] == "expired" for row in nodes(read(instrument, "invitations"))), "Progress did not observe expiry.")
    assert read(instrument, "progress") == {"asked": 3, "started": 2, "submitted": 1, "visitorSubmissions": 0}
    assert read(instrument, "results")["responses"] == 1
    response = (directory / "results-submitted-id").read_text()
    assert command("GET", f"/responses/{response}", 200)["respondentKind"] == "person"


if __name__ == "__main__":
    {"threshold": threshold, "prepare": progress_setup, "paused": paused_progress, "replayed": replayed_progress}[sys.argv[1]](Path(sys.argv[2]))
