"""Row 5: oversized, malformed and slow requests."""
import json, socket, time, urllib.parse
from vis import *

fx = fixtures()
iid, qs = fx["public"]["instrument"], fx["public"]["questions"]
unknown = iid[:-4] + "zzzz"
host, port = PUB.hostname, PUB.port
J = {"Content-Type": "application/json", "Origin": GOOD}
F = {"Content-Type": "application/x-www-form-urlencoded", "Origin": GOOD}


def show(label, r):
    print(f"{label:60} {r[0]} {r[2][:70]!r}")


big = json.dumps({"revision": 1, "answers": [], "pad": "x" * 70000})
show("JSON 70 KB, declared length, existing", req("POST", f"/f/{iid}", big, J))
show("JSON 70 KB, declared length, unknown", req("POST", f"/f/{unknown}", big, J))
show("form 70 KB, unknown", req("POST", f"/f/{unknown}/form", "a=" + "x" * 70000, F))

many = json.dumps({"revision": 1, "answers": [{"question": "q", "answer": {"kind": "text", "value": "v"}}] * 201})
show("JSON 201 answer entries, unknown instrument", req("POST", f"/f/{unknown}", many, J))
show("JSON 200 answer entries, unknown instrument", req("POST", f"/f/{unknown}", json.dumps({"revision": 1, "answers": [{}] * 200}), J))
show("form 201 fields, unknown instrument", req("POST", f"/f/{unknown}/form", "&".join(f"f{i}=v" for i in range(201)), F))
show("form repeated reserved field, unknown", req("POST", f"/f/{unknown}/form", "mondo_token=a&mondo_token=b&mondo_revision=1", F))
show("form invalid UTF-8, unknown", req("POST", f"/f/{unknown}/form", "a=%ff%fe", F))
# Many fields hidden inside one answer: field count is only the top-level answers array.
nested = json.dumps({"revision": 1, "answers": [{"question": qs[0], "answer": {"kind": "text", "value": "v", "x": list(range(9000))}}]})
show("one answer object carrying 9000 extra numbers", req("POST", f"/f/{iid}", nested, J))
deep = '{"revision":1,"answers":[' + "[" * 30000 + "]" * 30000 + "]}"
t = time.time(); show("30k-deep nested arrays (60 KB)", req("POST", f"/f/{iid}", deep, J)); print("   took %.2fs" % (time.time() - t))
t = time.time(); show("revision 1e1000000000", req("POST", f"/f/{iid}", '{"revision":1e1000000000,"answers":[]}', J)); print("   took %.2fs" % (time.time() - t))
t = time.time(); show("revision 1e400 (as a token-less body)", req("POST", f"/f/{iid}", '{"revision":1e400,"answers":[]}', J)); print("   took %.2fs" % (time.time() - t))
show("JSON body sent as text/plain", req("POST", f"/f/{iid}", '{"revision":1,"answers":[]}', {"Content-Type": "text/plain", "Origin": GOOD}))
show("form body as multipart", req("POST", f"/f/{iid}/form", "--x\r\n\r\n--x--", {"Content-Type": "multipart/form-data; boundary=x", "Origin": GOOD}))


def raw(data, read_timeout=20):
    s = socket.create_connection((host, port))
    s.sendall(data)
    s.settimeout(read_timeout)
    try:
        out = s.recv(400)
    except socket.timeout:
        out = b"<timeout>"
    s.close()
    return out


print("chunked 70 KB:", raw((f"POST /f/{unknown} HTTP/1.1\r\nHost: x\r\nX-Forwarded-For: 10.9.9.9\r\nContent-Type: application/json\r\nTransfer-Encoding: chunked\r\n\r\n").encode()
                           + b"".join(b"%x\r\n" % 1000 + b"x" * 1000 + b"\r\n" for _ in range(70)) + b"0\r\n\r\n").split(b"\r\n")[0])
print("9 KB of headers:", raw(f"GET /f/{iid} HTTP/1.1\r\nHost: x\r\nX-Pad: {'a' * 9000}\r\n\r\n".encode()).split(b"\r\n")[0])


def slow(label, head, trickle, interval):
    s = socket.create_connection((host, port))
    s.sendall(head)
    start = time.time()
    s.settimeout(1)
    while time.time() - start < 40:
        try:
            s.sendall(trickle)
        except OSError:
            print(f"{label}: write failed after {time.time() - start:.0f}s")
            return
        try:
            d = s.recv(200)
            print(f"{label}: server answered/closed after {time.time() - start:.0f}s: {d[:40]!r}")
            return
        except socket.timeout:
            pass
        time.sleep(interval)
    print(f"{label}: still open after 40s")


slow("slow headers, 1 byte / 3s", b"GET /f/x HTTP/1.1\r\n", b"X", 3)
slow("slow body, 10 bytes / 3s", f"POST /f/{iid} HTTP/1.1\r\nHost: x\r\nContent-Type: application/json\r\nContent-Length: 60000\r\n\r\n".encode(), b"x" * 10, 3)
s = socket.create_connection((host, port)); t = time.time(); s.settimeout(40)
d = s.recv(10); print(f"idle connection, nothing sent: closed after {time.time() - t:.0f}s ({d!r})")
