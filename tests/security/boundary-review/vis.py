"""Visitor client helpers for the boundary review."""
import http.client, json, os, random, time, urllib.parse

PUB = urllib.parse.urlparse(os.environ["PUB"])
H = os.environ["H"]
GOOD = "https://good.example"


def fixtures():
    out = {}
    for l in open(f"{H}/run/fixtures.txt"):
        st, js = l.split(" ", 1)
        out[st] = json.loads(js)
    return out


def client():
    return "10.%d.%d.%d" % (random.randint(0, 255), random.randint(0, 255), random.randint(1, 254))


def req(method, path, body=None, headers=None, xff=None):
    c = http.client.HTTPConnection(PUB.hostname, PUB.port, timeout=20)
    h = {"X-Forwarded-For": xff or client()}
    h.update(headers or {})
    c.request(method, path, body=body, headers=h)
    r = c.getresponse()
    b = r.read()
    hdrs = dict(r.getheaders())
    c.close()
    return r.status, hdrs, b


def read_form(iid, origin=GOOD):
    s, h, b = req("GET", f"/f/{iid}", headers={"Origin": origin} if origin else {})
    assert s == 200, (s, b)
    return json.loads(b)


def answers(qs, name="Ada", email="ada@example.com", visited=True):
    return [
        {"question": qs[0], "answer": {"kind": "text", "value": name}},
        {"question": qs[1], "answer": {"kind": "text", "value": email}},
        {"question": qs[2], "answer": {"kind": "boolean", "value": visited}},
    ]


def submit(iid, body, origin=GOOD, key=None, xff=None):
    h = {"Content-Type": "application/json"}
    if origin:
        h["Origin"] = origin
    if key:
        h["Idempotency-Key"] = key
    s, hd, b = req("POST", f"/f/{iid}", body=json.dumps(body), headers=h, xff=xff)
    return s, hd, b


def owner_results(iid):
    """Count visitor submissions through the owner's progress read."""
    import urllib.request
    rq = urllib.request.Request(os.environ["BASE"] + f"/instruments/{iid}/progress")
    rq.add_header("Authorization", "Bearer " + os.environ["OWNER"])
    try:
        with urllib.request.urlopen(rq) as r:
            return json.loads(r.read())
    except urllib.error.HTTPError as e:
        return {"error": e.code, "body": e.read().decode()}
