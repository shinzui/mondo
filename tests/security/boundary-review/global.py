"""Can one actor holding a single IPv6 /56 exhaust the process-wide
submission bucket, refusing a different visitor on a different instrument?"""
import http.client, json, os, threading, time, urllib.parse

PUB = urllib.parse.urlparse(os.environ["PUB"])
H = os.environ["H"]
fx = {l.split(" ", 1)[0]: json.loads(l.split(" ", 1)[1])["instrument"] for l in open(f"{H}/run/fixtures.txt")}
unknown = fx["public"][:-4] + "zzzz"
stop = time.time() + 6
sent = {"n": 0, "429": 0}


def flood(worker):
    c = http.client.HTTPConnection(PUB.hostname, PUB.port)
    i = worker
    while time.time() < stop:
        # 2001:db8:0:XX00::/56 -> 256 distinct /64 keys
        client = "2001:db8:0:%02x%02x::1" % (0x12, i % 256)
        c.request("POST", f"/f/{unknown}", body="{}", headers={"X-Forwarded-For": client, "Content-Type": "application/json"})
        r = c.getresponse(); r.read()
        sent["n"] += 1
        sent["429"] += r.status == 429
        i += 8


threads = [threading.Thread(target=flood, args=(w,)) for w in range(8)]
for t in threads: t.start()
time.sleep(3)
results = []
for k in range(5):
    c = http.client.HTTPConnection(PUB.hostname, PUB.port)
    c.request("POST", f"/f/{fx['public']}", body='{"revision":1,"answers":[]}',
              headers={"X-Forwarded-For": "198.51.100.%d" % (200 + k), "Content-Type": "application/json", "Origin": "https://good.example"})
    r = c.getresponse(); r.read(); results.append(r.status)
    time.sleep(0.3)
for t in threads: t.join()
print("flood requests:", sent["n"], "of which 429:", sent["429"])
print("five distinct legitimate visitors on another (public) instrument got:", results)
