"""Row 2: many addresses post one form; the cap holds under concurrency."""
import collections, json, threading, time
from vis import *
import mk

inst = mk.make("public", {"enabled": True, "allowedOrigins": [GOOD], "dailyCap": 5})
iid, qs = inst["instrument"], inst["questions"]
open(f"{H}/run/cap.json", "w").write(json.dumps(inst))
tokens = [read_form(iid)["token"] for _ in range(30)]
time.sleep(2.2)
results = collections.Counter()
accepted_tokens = []


def go(i, tok):
    s, h, b = submit(iid, {"revision": 1, "token": tok, "answers": answers(qs, name=f"Cap {i}", email=f"c{i}@example.com")},
                     xff=f"198.51.100.{i + 1}")
    code = json.loads(b).get("code") if s != 200 else "received"
    results[(s, code, h.get("Retry-After") is not None)] += 1
    if s == 200:
        accepted_tokens.append((i, tok))


for wave in range(2):
    ts = [threading.Thread(target=go, args=(wave * 15 + i, tokens[wave * 15 + i])) for i in range(15)]
    [t.start() for t in ts]
    [t.join() for t in ts]
    time.sleep(1.1)
print("outcomes:", dict(results))
print("progress:", owner_results(iid))
# A retry of an accepted submission after the cap is full is still received.
i, tok = accepted_tokens[0]
s, h, b = submit(iid, {"revision": 1, "token": tok, "answers": answers(qs, name=f"Cap {i}", email=f"c{i}@example.com")})
print("retry of an accepted token at full cap:", s, b[:40])
