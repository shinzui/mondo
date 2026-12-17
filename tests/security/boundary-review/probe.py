"""Row 6: can a caller tell an instrument that exists from one that does not?"""
import hashlib, http.client, json, os, statistics, sys, time, random, urllib.parse

PUB = urllib.parse.urlparse(os.environ["PUB"])
fx = {}
for line in open(os.path.join(os.environ["H"], "run/fixtures.txt")):
    st, js = line.split(" ", 1)
    fx[st] = json.loads(js)["instrument"]
fx["unknown"] = fx["public"][:-4] + "zzzz"
fx["malformed"] = "not-an-id"


def ip():
    return "203.0.113.%d" % random.randint(1, 254) if random.random() < 0.5 else "198.51.100.%d" % random.randint(1, 254)


def req(method, path, body=None, headers=None):
    c = http.client.HTTPConnection(PUB.hostname, PUB.port, timeout=10)
    h = {"X-Forwarded-For": "10.%d.%d.%d" % (random.randint(0, 255), random.randint(0, 255), random.randint(1, 254))}
    h.update(headers or {})
    t = time.perf_counter()
    c.request(method, path, body=body, headers=h)
    r = c.getresponse()
    data = r.read()
    dt = time.perf_counter() - t
    hdrs = sorted((k, v) for k, v in r.getheaders() if k.lower() != "date")
    c.close()
    return r.status, hdrs, data, dt


CASES = {
    "GET json": lambda i: req("GET", f"/f/{i}", headers={"Origin": "https://good.example"}),
    "GET html": lambda i: req("GET", f"/f/{i}/form"),
    "OPTIONS": lambda i: req("OPTIONS", f"/f/{i}", headers={"Origin": "https://good.example", "Access-Control-Request-Method": "POST"}),
    "POST json": lambda i: req("POST", f"/f/{i}", body=json.dumps({"revision": 1, "answers": []}), headers={"Content-Type": "application/json", "Origin": "https://good.example"}),
    "POST form": lambda i: req("POST", f"/f/{i}/form", body="mondo_revision=1", headers={"Content-Type": "application/x-www-form-urlencoded", "Origin": "https://good.example"}),
    "HEAD": lambda i: req("HEAD", f"/f/{i}/form"),
    "PUT": lambda i: req("PUT", f"/f/{i}", body="{}", headers={"Content-Type": "application/json"}),
}

states = ["public", "private", "draft", "off", "closed", "unknown", "malformed"]
report = {}
for name, fn in CASES.items():
    rows = {}
    for st in states:
        s, h, b, _ = fn(fx[st])
        rows[st] = (s, h, hashlib.sha256(b).hexdigest()[:12], len(b), b[:160])
    hidden = {st: rows[st][:3] for st in states if st != "public"}
    same = len({json.dumps(v) for v in hidden.values()}) == 1
    print(f"== {name}: non-public identical={same}")
    for st in states:
        s, h, d, n, b = rows[st]
        print(f"  {st:9} {s} len={n} body={d}")
    if not same:
        for st in states:
            print("   ", st, rows[st][1])
    report[name] = same

# Timing: unknown vs private vs closed vs off on the JSON read and the form post.
print("== timing (ms, median of 40, interleaved)")
for name in ["GET json", "POST json"]:
    samples = {st: [] for st in ["unknown", "private", "draft", "off", "closed", "malformed"]}
    for _ in range(40):
        for st in samples:
            samples[st].append(CASES[name](fx[st])[3] * 1000)
    print(" ", name, {st: round(statistics.median(v), 3) for st, v in samples.items()})
