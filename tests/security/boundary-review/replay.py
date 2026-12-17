"""Row 4: replay of a captured submission."""
import base64, json, time
from vis import *
import mk

fx = fixtures()
iid, qs = fx["public"]["instrument"], fx["public"]["questions"]
other = mk.make("public")
print("progress before:", owner_results(iid)["visitorSubmissions"])

doc = read_form(iid)
tok = doc["token"]
time.sleep(2.1)
body = {"revision": 1, "token": tok, "answers": answers(qs, name="Replay me")}
r1 = submit(iid, body)
r2 = submit(iid, body)
reordered = dict(body, answers=list(reversed(body["answers"])))
r3 = submit(iid, reordered)
diff = dict(body, answers=answers(qs, name="Replay me but changed"))
r4 = submit(iid, diff)
print("first", r1[0], "| identical replay", r2[0], r2[2][:30], "| reordered", r3[0], "| different answers", r4[0], r4[2][:40])
print("progress after (expect +1):", owner_results(iid)["visitorSubmissions"])

# A token minted for one instrument presented to another.
t_other = read_form(other["instrument"])["token"]
time.sleep(2.1)
x = submit(iid, {"revision": 1, "token": t_other, "answers": answers(qs, name="Cross")})
print("token of another instrument:", x[0], x[2][:60])

# Tampering: flip a byte of the payload, re-encode; and swap in another signature.
body_b64, sig = tok.split(".")
raw = bytearray(base64.urlsafe_b64decode(body_b64 + "=" * (-len(body_b64) % 4)))
raw[-1] ^= 1
forged = base64.urlsafe_b64encode(bytes(raw)).decode().rstrip("=") + "." + sig
y = submit(iid, {"revision": 1, "token": forged, "answers": answers(qs, name="Forged")})
print("tampered nonce:", y[0], y[2][:60])
z = submit(iid, {"revision": 1, "token": tok + "A", "answers": answers(qs, name="Forged2")})
print("garbled signature:", z[0], z[2][:60])
w = submit(iid, {"revision": 1, "token": "", "answers": answers(qs, name="Empty")})
print("empty token string:", w[0], w[2][:60])
n = submit(iid, {"revision": 1, "token": None, "answers": answers(qs, name="Null")})
print("null token (no plain posts):", n[0], n[2][:60])
t2 = read_form(iid)["token"]; time.sleep(2.1)
v = submit(iid, {"revision": 2, "token": t2, "answers": answers(qs, name="Rev2")})
print("revision in body differs from token:", v[0], v[2][:60])
k = submit(iid, {"revision": 1, "answers": answers(qs, name="Keyed")}, key="k" * 20)
print("tokenless with Idempotency-Key, plain posts off:", k[0], k[2][:60])
print("progress final (expect same as after):", owner_results(iid)["visitorSubmissions"])
