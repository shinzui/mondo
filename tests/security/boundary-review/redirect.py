"""Row 11: the redirect after submission."""
import json, time, urllib.parse
from vis import *
import mk

inst = mk.make("private")
iid = inst["instrument"]
CANDIDATES = [
    "https://good.example/thanks",
    "https://good.example.evil.example/",
    "https://good.example@evil.example/",
    "https://evil.example\\@good.example/",
    "https://good.example%2F@evil.example/",
    "//evil.example/",
    "javascript:alert(1)",
    "http://good.example/thanks",
    "https://GOOD.EXAMPLE/thanks",
    "https://good.example:443/thanks",
    "https://good.example:8443/thanks",
    "https://good.example/\r\nSet-Cookie: a=b",
    "https://good.example/ok\tx",
    "https://good.example/../../@evil.example",
    "https://good.example/%0d%0aSet-Cookie:%20a=b",
    "https://good.example#@evil.example",
    "https://good.example?next=https://evil.example",
    "https://good.example/" + "a" * 2100,
]
accepted = []
for url in CANDIDATES:
    s, b = mk.call("PUT", f"/instruments/{iid}/public-access", {"enabled": True, "allowedOrigins": ["https://good.example"], "plainPost": True, "successUrl": url})
    code = b.get("code") if isinstance(b, dict) else b
    items = [i.get("code") for i in (b.get("items") or [])] if isinstance(b, dict) and b.get("items") else ""
    print(f"{s} {code!s:28} {items!s:40} {url[:60]!r}")
    if s == 200:
        accepted.append(url)

# Agent and other owner may not set it.
print("agent:", mk.call("PUT", f"/instruments/{iid}/public-access", {"enabled": True, "allowedOrigins": ["https://good.example"]}, token=os.environ["AGENT"])[0],
      "other owner:", mk.call("PUT", f"/instruments/{iid}/public-access", {"enabled": True, "allowedOrigins": ["https://good.example"]}, token=os.environ["OTHER"])[0])

# Final setting, then a plain post trying to steer the redirect.
mk.call("PUT", f"/instruments/{iid}/public-access", {"enabled": True, "allowedOrigins": ["https://good.example"], "plainPost": True, "successUrl": "https://good.example/thanks?ref=form"})
qs = inst["questions"]
body = urllib.parse.urlencode([("mondo_revision", "1"), (qs[0], "Ann"), (qs[1], "ann@example.com"), ("successUrl", "https://evil.example"), ("mondo_key", "k" * 20)])
s, h, out = req("POST", f"/f/{iid}/form?successUrl=https://evil.example&next=https://evil.example", body,
                {"Content-Type": "application/x-www-form-urlencoded", "Origin": GOOD, "Referer": "https://evil.example/"})
print("post with steering attempts:", s, h.get("Location"), out[:80])
body = urllib.parse.urlencode([("mondo_revision", "1"), (qs[0], "Ann"), (qs[1], "ann@example.com"), ("mondo_key", "q" * 20)])
s, h, out = req("POST", f"/f/{iid}/form?successUrl=https://evil.example", body, {"Content-Type": "application/x-www-form-urlencoded", "Origin": GOOD, "Referer": "https://evil.example/"})
print("post with query steering only:", s, h.get("Location"))
# Owner then removes the origin the success URL sits under.
s, b = mk.call("PUT", f"/instruments/{iid}/public-access", {"enabled": True, "allowedOrigins": ["https://other.example"], "plainPost": True, "successUrl": "https://good.example/thanks"})
print("success URL outside the allowed origins:", s, b.get("code") if isinstance(b, dict) else b)
