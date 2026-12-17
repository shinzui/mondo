"""Fixture helper for the boundary review: create instruments over the
authenticated API. Usage: python3 mk.py <state> [access-json]
state: draft | private | public | closed | off | invited"""
import json, os, sys, uuid, urllib.request

BASE = os.environ["BASE"]


def call(method, path, body=None, token=None, key=True, headers=None):
    data = None if body is None else json.dumps(body).encode()
    req = urllib.request.Request(BASE + path, data=data, method=method)
    req.add_header("Authorization", "Bearer " + (token or os.environ["OWNER"]))
    if key:
        req.add_header("Idempotency-Key", "review-" + uuid.uuid4().hex)
    if data is not None:
        req.add_header("Content-Type", "application/json")
    for k, v in (headers or {}).items():
        req.add_header(k, v)
    try:
        with urllib.request.urlopen(req) as r:
            raw = r.read()
            return r.status, (json.loads(raw) if raw else None)
    except urllib.error.HTTPError as e:
        raw = e.read()
        try:
            return e.code, json.loads(raw)
        except Exception:
            return e.code, raw.decode(errors="replace")


QUESTIONS = [
    {"prompt": "Your <b>name</b> \"q\" <script>alert(1)</script>", "domain": {"kind": "text", "maxLength": 200}, "required": True},
    {"prompt": "Your email", "domain": {"kind": "formattedText", "format": "email"}, "required": True},
    {"prompt": "Visited?", "domain": {"kind": "yesNo"}, "required": False},
]


def make(state, access=None, token=None, consent="Consent <img src=x onerror=alert(1)>"):
    s, b = call("POST", "/instruments", {"title": "SECRET-TITLE-" + uuid.uuid4().hex[:6], "identityPolicy": "attributed"}, token)
    assert s == 201, (s, b)
    iid = b["instrumentId"]
    out = {"instrument": iid}
    if state == "draft":
        return out
    s, b = call("PUT", f"/instruments/{iid}/draft", {"consentText": consent, "questions": QUESTIONS}, token)
    assert s == 200, (s, b)
    s, b = call("POST", f"/instruments/{iid}/revisions", {"draftSequence": 1, "expectedCurrentRevision": 0}, token)
    assert s == 201, (s, b)
    out["questions"] = [q["id"] for q in b["definition"]["questions"]]
    s, b = call("PUT", f"/instruments/{iid}/settings", {"voluntary": False, "retentionDays": 30}, token)
    assert s == 200, (s, b)
    if state == "published":
        return out
    s, b = call("POST", f"/instruments/{iid}/open", {}, token)
    assert s == 200, (s, b)
    if state == "private":
        return out
    acc = access or {"enabled": True, "allowedOrigins": ["https://good.example"]}
    s, b = call("PUT", f"/instruments/{iid}/public-access", acc, token)
    assert s == 200, (s, b)
    if state == "off":
        acc = dict(acc, enabled=False)
        s, b = call("PUT", f"/instruments/{iid}/public-access", acc, token)
        assert s == 200, (s, b)
    if state == "closed":
        s, b = call("POST", f"/instruments/{iid}/close", {}, token)
        out["close"] = s
    return out


if __name__ == "__main__":
    st = sys.argv[1]
    acc = json.loads(sys.argv[2]) if len(sys.argv) > 2 else None
    print(json.dumps(make(st, acc)))
