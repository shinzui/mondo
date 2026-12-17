"""Row 7: a foreign site posting for the visitor or framing the form."""
import json, time
from vis import *

fx = fixtures()
iid, qs = fx["public"]["instrument"], fx["public"]["questions"]
EVIL = "https://evil.example"
KEEP = ("Access-Control-Allow-Origin", "Access-Control-Allow-Methods", "Access-Control-Allow-Credentials",
        "Content-Security-Policy", "X-Frame-Options", "Set-Cookie", "Referrer-Policy", "Location")


def hdrs(h):
    return {k: v for k, v in h.items() if k in KEEP}


def line(label, r):
    print(f"{label:58} {r[0]} {hdrs(r[1])} {r[2][:50]!r}")


line("GET json from allowed origin", req("GET", f"/f/{iid}", headers={"Origin": GOOD}))
line("GET json from evil origin", req("GET", f"/f/{iid}", headers={"Origin": EVIL}))
line("GET json with Origin: null", req("GET", f"/f/{iid}", headers={"Origin": "null"}))
line("preflight allowed", req("OPTIONS", f"/f/{iid}", headers={"Origin": GOOD, "Access-Control-Request-Method": "POST"}))
line("preflight evil", req("OPTIONS", f"/f/{iid}", headers={"Origin": EVIL, "Access-Control-Request-Method": "POST"}))
line("preflight allowed origin, uppercase", req("OPTIONS", f"/f/{iid}", headers={"Origin": "HTTPS://GOOD.EXAMPLE", "Access-Control-Request-Method": "POST"}))
line("preflight allowed origin + :443", req("OPTIONS", f"/f/{iid}", headers={"Origin": "https://good.example:443", "Access-Control-Request-Method": "POST"}))
line("preflight http://good.example (scheme downgrade)", req("OPTIONS", f"/f/{iid}", headers={"Origin": "http://good.example", "Access-Control-Request-Method": "POST"}))
line("preflight good.example.evil.example", req("OPTIONS", f"/f/{iid}", headers={"Origin": "https://good.example.evil.example", "Access-Control-Request-Method": "POST"}))
tok = read_form(iid)["token"]; time.sleep(2.1)
line("JSON post with valid token from evil origin", submit(iid, {"revision": 1, "token": tok, "answers": answers(qs, name="evil")}, origin=EVIL))
line("JSON post, two Origin headers (allowed, evil)", req("POST", f"/f/{iid}", json.dumps({"revision": 1, "token": tok, "answers": answers(qs)}),
                                                             headers={"Content-Type": "application/json", "Origin": GOOD + "\r\nOrigin: " + EVIL}) if False else (0, {}, b"(skipped: http.client forbids)"))
line("form post from evil origin (no token)", req("POST", f"/f/{iid}/form", f"mondo_revision=1&{qs[0]}=x", {"Content-Type": "application/x-www-form-urlencoded", "Origin": EVIL}))
line("form post with Origin: null", req("POST", f"/f/{iid}/form", f"mondo_revision=1&{qs[0]}=x", {"Content-Type": "application/x-www-form-urlencoded", "Origin": "null"}))
line("form post without Origin", req("POST", f"/f/{iid}/form", f"mondo_revision=1&{qs[0]}=x", {"Content-Type": "application/x-www-form-urlencoded"}))
line("form post enctype text/plain from evil", req("POST", f"/f/{iid}/form", "a=b", {"Content-Type": "text/plain", "Origin": EVIL}))
line("served form page (allowed origins set)", req("GET", f"/f/{iid}/form"))
line("served form page with cookie + bearer sent", req("GET", f"/f/{iid}/form", headers={"Cookie": "session=abc", "Authorization": "Bearer " + os.environ["OWNER"]}))
line("404 page", req("GET", f"/f/{iid[:-4]}zzzz/form"))
line("route outside the table", req("GET", "/instruments"))
