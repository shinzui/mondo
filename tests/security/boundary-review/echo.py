"""Row 9: markup submitted as answers, echoed values, owner-authored text."""
import re, time, urllib.parse
from vis import *
import mk

fx = fixtures()
iid, qs = fx["public"]["instrument"], fx["public"]["questions"]
BASEORIGIN = os.environ["PUB"]
P1 = '"><script>alert(1)</script></textarea><img src=x onerror=alert(2)>'
P2 = "x\"' onfocus=alert(3) autofocus=\"<svg/onload=alert(4)>"

s, h, page = req("GET", f"/f/{iid}/form")
html = page.decode()
tok = re.search(r'name="mondo_token" value="([^"]+)"', html).group(1)
print("owner prompt rendered escaped:", "&lt;script&gt;alert(1)&lt;/script&gt;" in html and "<script>alert(1)" not in html)
print("owner consent rendered escaped:", "&lt;img src=x onerror=alert(1)&gt;" in html)
print("script tags on the page:", len(re.findall(r"<script", html)), "(work.js only)")
time.sleep(2.1)
body = urllib.parse.urlencode([("mondo_token", tok), ("mondo_revision", "1"), (qs[0], P1), (qs[1], P2), (qs[2], "maybe")])
s, h, out = req("POST", f"/f/{iid}/form", body, {"Content-Type": "application/x-www-form-urlencoded", "Origin": BASEORIGIN})
o = out.decode()
print("422 status:", s, "CSP:", h.get("Content-Security-Policy", "")[:60])
print("raw payload 1 present unescaped:", P1 in o, "| raw payload 2 present unescaped:", P2 in o)
for m in re.finditer(r"(<textarea[^>]*>[^<]*</textarea>|<input[^>]*type=\"email\"[^>]*>)", o):
    print("   echoed:", m.group(0)[:220])
print("script tags on the 422 page:", len(re.findall(r"<script", o)))

# Static page post with plain posts on: problems listed by prompt.
plain = mk.make("public", {"enabled": True, "allowedOrigins": ["https://good.example"], "plainPost": True})
pq = plain["questions"]
body = urllib.parse.urlencode([("mondo_revision", "1"), (pq[0], P1), (pq[1], P2)])
s, h, out = req("POST", f"/f/{plain['instrument']}/form", body, {"Content-Type": "application/x-www-form-urlencoded", "Origin": GOOD})
o = out.decode()
print("static 422:", s, "| payload echoed:", P1 in o or P2 in o or "alert(2)" in o, "| prompt escaped:", "&lt;script&gt;" in o)
print("open(plain):", plain["instrument"])
open(f"{H}/run/plain.json", "w").write(json.dumps(plain))
