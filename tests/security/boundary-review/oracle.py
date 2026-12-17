"""Row 3: is a dropped submission really indistinguishable from an
acceptance? A drop leaves the token's nonce unspent, so a second submission
under the same token with different answers tells them apart."""
import json, time
from vis import *

fx = fixtures()
iid, qs = fx["public"]["instrument"], fx["public"]["questions"]


def trial(label, first_body_fn, wait_first):
    doc = read_form(iid)
    tok = doc["token"]
    time.sleep(wait_first)
    s1, h1, b1 = submit(iid, first_body_fn(tok))
    time.sleep(2.2)
    s2, h2, b2 = submit(iid, {"revision": 1, "token": tok, "answers": answers(qs, name="Second " + label)})
    print(f"{label:28} first={s1} {b1.decode()[:40]:40} retry-with-other-answers={s2} {b2.decode()[:60]}")
    return s1, b1, h1


print("progress before:", owner_results(iid))
ok = lambda tok: {"revision": 1, "token": tok, "answers": answers(qs, name="Accepted one")}
fast = lambda tok: {"revision": 1, "token": tok, "answers": answers(qs, name="Too fast")}
decoy = lambda tok: {"revision": 1, "token": tok, "website": "http://spam", "answers": answers(qs, name="Decoy")}
a = trial("accepted (waited 2.2s)", ok, 2.2)
b = trial("dropped: too fast (0s)", fast, 0)
c = trial("dropped: decoy filled", decoy, 2.2)
print("first replies identical (status, body):", len({(x[0], x[1]) for x in (a, b, c)}) == 1)
print("first reply headers identical:", len({json.dumps(sorted((k, v) for k, v in x[2].items() if k != "Date")) for x in (a, b, c)}) == 1)
print("progress after:", owner_results(iid))
