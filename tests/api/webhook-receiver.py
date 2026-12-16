import collections
import hashlib
import hmac
import http.server
import json
import os
from pathlib import Path
import socket
import sys


directory = Path(sys.argv[1])
secret = os.environ["MONDO_WEBHOOK_SIGNING_KEY"].encode()
attempts = collections.Counter()
effects = set()
failed = set()
contracts = collections.defaultdict(list)
for path in Path("tests/contracts").glob("*-v1.json"):
    fixture = json.loads(path.read_text())
    contracts[fixture["type"]].append({key: type(value) for key, value in fixture.items()})

optional_fields = {
    "invitation.issued": {"deadline", "subject"},
    "invitation.revoked": {"deadline", "subject"},
    "invitation.expired": {"deadline", "subject"},
    "response.submitted": {"subject"},
}


def valid_shape(fact):
    fields = {key: type(value) for key, value in fact.items()}
    kind = fact.get("type")
    for shape in contracts[kind]:
        if shape.keys() - fields.keys() <= optional_fields.get(kind, set()) and all(
            shape.get(key) == value for key, value in fields.items()
        ):
            return True
    return False


class Receiver(http.server.BaseHTTPRequestHandler):
    def do_POST(self):
        if self.path != "/events":
            self.send_error(404)
            return
        body = self.rfile.read(int(self.headers["Content-Length"]))
        fact = json.loads(body)
        if not valid_shape(fact) or fact.get("schemaVersion") != 1:
            self.send_error(400)
            return
        identifier = self.headers.get("Mondo-Event-Id")
        expected = "sha256=" + hmac.new(secret, body, hashlib.sha256).hexdigest()
        if identifier != fact["eventId"] or not hmac.compare_digest(expected, self.headers.get("Mondo-Signature", "")):
            self.send_error(400)
            return
        attempts[identifier] += 1
        kind = fact["type"]
        scenario = (fact["instrumentId"], kind)
        if kind == "response.withdrawn" and (directory / "block-withdrawal").exists():
            status = 503
        elif kind == "revision.published" and scenario not in failed:
            failed.add(scenario)
            status = 500
        else:
            status = 204
        applied = status == 204 and identifier not in effects
        if applied:
            effects.add(identifier)
        lost_ack = kind == "instrument.opened" and applied
        with (directory / "webhook.jsonl").open("a") as output:
            print(json.dumps({"fact": fact, "attempt": attempts[identifier], "applied": applied, "status": None if lost_ack else status}), file=output)
        if lost_ack:
            self.connection.shutdown(socket.SHUT_RDWR)
            return
        self.send_response(status)
        self.end_headers()

    def log_message(self, *_):
        pass


with http.server.HTTPServer(("127.0.0.1", 0), Receiver) as server:
    (directory / "webhook-port").write_text(str(server.server_port))
    server.serve_forever()
