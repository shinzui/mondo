"""Row 12 and discard authorization."""
import datetime, json, os, time
from vis import *
import mk

E = os.environ
inv = json.load(open(f"{H}/run/invited.json"))
pub = inv["on_public"]["instrument"]            # owner's public instrument, holds visitor + 1 invited response
invited_resp = inv["on_public"]["response"]
cap = json.load(open(f"{H}/run/cap.json"))     # owner's capped instrument, 5 visitor responses
# A public instrument owned by "other", with one visitor response.
other = mk.make("public", token=E["OTHER"])
tok = read_form(other["instrument"])["token"]; time.sleep(2.1)
s, h, b = submit(other["instrument"], {"revision": 1, "token": tok, "answers": answers(other["questions"], name="Other's visitor")})
assert s == 200


def visitor_ids(iid):
    out = os.popen(f"{os.path.dirname(os.path.abspath(__file__))}/q.sh psql -XAt -c \"SELECT response_id FROM mondo.response_state WHERE instrument_id='{iid}' AND visitor ORDER BY submitted_at\"").read().split()
    return out


mine = visitor_ids(cap["instrument"])
theirs = visitor_ids(other["instrument"])
print("visitor responses: mine", len(mine), "theirs", len(theirs))
D = lambda iid, rid, token: mk.call("POST", f"/instruments/{iid}/visitor-responses/{rid}/discard", None, token=token)
code = lambda r: (r[0], r[1].get("code") if isinstance(r[1], dict) else r[1])
print("agent acting for owner, own instrument:", code(D(cap["instrument"], mine[0], E["AGENT"])))
print("other owner, owner's instrument:       ", code(D(cap["instrument"], mine[0], E["OTHER"])))
print("owner, other's response under own path:", code(D(cap["instrument"], theirs[0], E["OWNER"])))
print("owner, own response under other's path:", code(D(other["instrument"], mine[0], E["OWNER"])))
print("owner, invited response on own instr.:  ", code(D(pub, invited_resp, E["OWNER"])))
print("owner, malformed response id:          ", code(D(cap["instrument"], "response_bogus", E["OWNER"])))
now = datetime.datetime.now(datetime.timezone.utc)
fr, to = (now - datetime.timedelta(hours=2)).isoformat().replace("+00:00", "Z"), now.isoformat().replace("+00:00", "Z")
P = lambda iid, token: mk.call("GET", f"/instruments/{iid}/visitor-responses/discards/preview?submittedFrom={fr}&submittedTo={to}", None, token=token, key=False)
print("preview own public instrument (visitor only):", P(pub, E["OWNER"]), "| other owner:", code(P(pub, E["OTHER"])), "| agent:", code(P(pub, E["AGENT"])))
W = lambda iid, n, token: mk.call("POST", f"/instruments/{iid}/visitor-responses/discards", {"submittedFrom": fr, "submittedTo": to, "expectedCount": n}, token=token)
print("window with stale count:", code(W(cap["instrument"], 99, E["OWNER"])))
print("window in the future:", code(mk.call("POST", f"/instruments/{cap['instrument']}/visitor-responses/discards", {"submittedFrom": fr, "submittedTo": "2099-01-01T00:00:00Z", "expectedCount": 5})))
print("operator agent (acts for other) on owner's instrument:", code(D(cap["instrument"], mine[0], E["OPAGENT"])))
r = D(cap["instrument"], mine[1], E["OWNER"]); print("owner discards one:", code(r), r[1])
removal = r[1].get("removalId")
print("status as other owner:", code(mk.call("GET", f"/instruments/{cap['instrument']}/visitor-responses/discards/{removal}", None, token=E["OTHER"], key=False)))
print("status under another instrument path:", code(mk.call("GET", f"/instruments/{pub}/visitor-responses/discards/{removal}", None, key=False)))
print("window discard of the rest:", W(cap["instrument"], len(mine) - 2, E["OWNER"]))
print("progress right after:", owner_results(cap["instrument"]))
print("operator erasure of the invited response by responseId:",
      code(mk.call("POST", "/operator/erasures", {"responseId": invited_resp}, token=E["OPER"])))
print("non-operator erasure:", code(mk.call("POST", "/operator/erasures", {"responseId": theirs[0]}, token=E["OWNER"])))
json.dump({"mine": mine, "theirs": theirs, "other": other}, open(f"{H}/run/discard.json", "w"))
