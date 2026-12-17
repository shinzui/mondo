"""Row 1: one address posting in a loop. Same 429 for existing and unknown;
no database statement by the public role while refusing."""
import http.client, json, os, sys, time, urllib.parse

PUB = urllib.parse.urlparse(os.environ["PUB"])
H = os.environ["H"]
fx = {l.split(" ", 1)[0]: json.loads(l.split(" ", 1)[1])["instrument"] for l in open(f"{H}/run/fixtures.txt")}
unknown = fx["public"][:-4] + "zzzz"
LOG = f"{H}/run/postgres.log"


def post(path, client, body='{"revision":1,"answers":[]}', ctype="application/json"):
    c = http.client.HTTPConnection(PUB.hostname, PUB.port)
    c.request("POST", path, body=body, headers={"X-Forwarded-For": client, "Content-Type": ctype})
    r = c.getresponse()
    b = r.read()
    h = sorted((k, v) for k, v in r.getheaders() if k.lower() != "date")
    return r.status, h, b


def public_statements():
    return sum(1 for l in open(LOG, errors="replace") if "user=mondo_public" in l and ("execute" in l or "statement:" in l))


client = sys.argv[1] if len(sys.argv) > 1 else "192.0.2.77"
seq = []
for i in range(6):
    seq.append(post(f"/f/{fx['public']}", client)[0])
print("first six (existing):", seq)
time.sleep(0.5)
before = public_statements()
a = [post(f"/f/{fx['public']}", client) for _ in range(20)]
b = [post(f"/f/{unknown}", client) for _ in range(20)]
c = [post(f"/f/{fx['private']}/form", client, "mondo_revision=1", "application/x-www-form-urlencoded") for _ in range(5)]
time.sleep(1)
after = public_statements()
print("existing 429s:", {x[0] for x in a}, "unknown 429s:", {x[0] for x in b}, "form:", {x[0] for x in c})
print("existing vs unknown identical (status, headers, body):",
      {(x[0], json.dumps(x[1]), x[2]) for x in a} == {(x[0], json.dumps(x[1]), x[2]) for x in b})
print("sample 429:", a[0][0], a[0][1], a[0][2][:200])
print("sample form 429:", c[0][0], [h for h in c[0][1] if h[0] in ("Content-Type", "Retry-After")])
print("public-role statements logged during refusals:", after - before)
