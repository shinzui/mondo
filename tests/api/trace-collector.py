import http.server
import pathlib
import sys


directory = pathlib.Path(sys.argv[1])


class Collector(http.server.BaseHTTPRequestHandler):
    def do_POST(self):
        process = self.headers.get("x-test-process")
        if self.path != "/v1/traces" or process not in ("server", "worker", "public"):
            self.send_error(404)
            return
        body = self.rfile.read(int(self.headers["Content-Length"]))
        with (directory / f"{process}.otlp").open("ab") as output:
            output.write(body)
        self.send_response(200)
        self.send_header("Content-Type", "application/x-protobuf")
        self.send_header("Content-Length", "0")
        self.end_headers()

    def log_message(self, *_):
        pass


with http.server.HTTPServer(("127.0.0.1", 0), Collector) as server:
    (directory / "otlp-port").write_text(str(server.server_port))
    server.serve_forever()
