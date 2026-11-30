"""Serve Freso Field on loopback with App Check credentials kept on this Mac."""
import argparse
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
import json
import math
import os
from pathlib import Path
import re
import stat
import time
from urllib.parse import quote, unquote, urlsplit
from urllib.request import HTTPRedirectHandler, Request, build_opener

ROOT = Path(__file__).resolve().parents[1]
CONFIG = Path.home() / ".config/freso-field/local-cloud.json"
PROJECT = "/__freso/project"
ATTEST = "/__freso/attest"
REFRESH = "/__freso/market-refresh"
PUBLIC_FIELDS = ("projectId", "appId", "apiKey")
PUBLIC_DEMOS = {
    "freso-field-demo.mp4",
    "freso-android-harvest-demo.mp4",
    "freso-android-harvest-demo-landscape.mp4",
    "freso-android-harvest-demo.srt",
    "freso-android-harvest-demo-v2.mp4",
    "freso-android-harvest-demo-v2-landscape.mp4",
    "freso-android-harvest-demo-v2.srt",
    "freso-android-harvest-demo-v2-landscape.srt",
}


def read_config(path):
    # Check permissions and read through the same descriptor. A symlink or an
    # unexpectedly shared file must never become a source of debug credentials.
    with os.fdopen(os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK), "r") as stream:
        info = os.fstat(stream.fileno())
        if not stat.S_ISREG(info.st_mode) or stat.S_IMODE(info.st_mode) != 0o600 or info.st_uid != os.getuid():
            raise ValueError("unavailable")
        if info.st_size > 65536:
            raise ValueError("unavailable")
        values = json.load(stream)
    if not isinstance(values, dict) or not isinstance(values.get("firebaseConfig"), dict):
        raise ValueError("unavailable")
    public = {key: values["firebaseConfig"].get(key) for key in PUBLIC_FIELDS}
    secret = values.get("debugAppCheck")
    if not all(isinstance(x, str) and x.strip() for x in (*public.values(), secret)):
        raise ValueError("unavailable")
    result = {"configured": True, "firebaseConfig": public}
    if isinstance(values.get("cloudModel"), str) and values["cloudModel"].strip():
        result["cloudModel"] = values["cloudModel"].strip()
    return result, secret


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def exchange(public, debug_token):
    config = public["firebaseConfig"]
    url = "https://firebaseappcheck.googleapis.com/v1/projects/{}/apps/{}:exchangeDebugToken".format(
        quote(config["projectId"], safe=""), quote(config["appId"], safe=""))
    req = Request(url, method="POST", data=json.dumps({"debugToken": debug_token}).encode(),
                  headers={"Content-Type": "application/json", "X-Goog-Api-Key": config["apiKey"]})
    with build_opener(NoRedirect()).open(req, timeout=15) as response:
        result = json.loads(response.read(65536))
    token, ttl = result.get("token"), result.get("ttl")
    if not isinstance(token, str) or not token or not isinstance(ttl, str) or not re.fullmatch(r"\d+(?:\.\d+)?s", ttl):
        raise ValueError("invalid exchange")
    lifetime = float(ttl[:-1])
    if not math.isfinite(lifetime) or lifetime <= 0:
        raise ValueError("invalid exchange")
    return {"token": token, "expireTimeMillis": int((time.time() + lifetime) * 1000)}


class Handler(SimpleHTTPRequestHandler):
    def log_message(self, *args):
        # Request targets, GET parameters, upstream errors and credentials stay out of logs.
        pass

    def one_header(self, name):
        values = self.headers.get_all(name, [])
        return values[0] if len(values) == 1 else None

    def end_headers(self):
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("X-Frame-Options", "DENY")
        self.send_header("Cross-Origin-Resource-Policy", "same-origin")
        super().end_headers()

    def json_response(self, code, payload):
        body = json.dumps(payload, separators=(",", ":"), allow_nan=False).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(body)

    def valid_host(self):
        port = self.server.server_port
        return self.one_header("Host") in {f"127.0.0.1:{port}", f"localhost:{port}"}

    def serve_read(self, head=False):
        if not self.valid_host():
            return self.json_response(403, {"error": "host"})
        if self.path == PROJECT:
            try:
                public, _ = read_config(self.server.config_path)
            except (OSError, ValueError):
                public = {"configured": False}
            return self.json_response(200, public)
        if self.path in {ATTEST, REFRESH}:
            return self.json_response(405, {"error": "method"})
        # A fixed list of website directories keeps private and project tooling
        # files outside the static server, including any links out of the site.
        try:
            pathname = unquote(urlsplit(self.path).path).lstrip("/") or "index.html"
            path = (ROOT / pathname).resolve()
            relative = path.relative_to(ROOT)
        except (ValueError, OSError, RuntimeError):
            return self.json_response(404, {"error": "missing"})
        if not path.is_file() or not relative.parts or any(s.startswith(".") for s in relative.parts):
            return self.json_response(404, {"error": "missing"})
        public_dirs = {"assets", "data", "src", "vendor"}
        is_demo = relative.parent == Path("output/demo") and relative.name in PUBLIC_DEMOS
        if not is_demo and relative.as_posix() not in {"index.html", "mobile-enquiry.html", "sw.js", "package.json"} and relative.parts[0] not in public_dirs:
            return self.json_response(404, {"error": "missing"})
        # Serve the verified canonical file, including index.html at the root.
        self.path = "/" + quote(relative.as_posix())
        if head:
            return super().do_HEAD()
        return super().do_GET()

    def do_GET(self):
        return self.serve_read()

    def do_HEAD(self):
        return self.serve_read(head=True)

    def do_POST(self):
        if not self.valid_host():
            return self.json_response(403, {"error": "host"})
        if self.path not in {ATTEST, REFRESH}:
            return self.json_response(404, {"error": "missing"})
        origin = "http://" + self.one_header("Host")
        if self.one_header("Origin") != origin or self.one_header("X-Freso-Client") != "field":
            return self.json_response(403, {"error": "origin"})
        if self.headers.get_all("Sec-Fetch-Site") and self.one_header("Sec-Fetch-Site") != "same-origin":
            return self.json_response(403, {"error": "origin"})
        if self.headers.get_all("Transfer-Encoding") or self.headers.get_all("Content-Length", ["0"]) != ["0"]:
            return self.json_response(400, {"error": "empty body required"})
        if self.path == REFRESH:
            try:
                snapshot = self.server.market_snapshot()
            except MarketUnavailable as problem:
                return self.json_response(503, {"error": str(problem)})
            except Exception:
                return self.json_response(503, {"error": "Latest official market quotes are unavailable. Use the saved snapshot."})
            return self.json_response(200, snapshot)
        try:
            public, secret = read_config(self.server.config_path)
        except (OSError, ValueError):
            return self.json_response(503, {"error": "local configuration unavailable"})
        try:
            token = self.server.exchange_token(public, secret)
        except (OSError, ValueError, TypeError, AttributeError, OverflowError):
            return self.json_response(502, {"error": "Firebase App Check exchange failed"})
        return self.json_response(200, token)


class MarketUnavailable(Exception):
    pass


def load_market_snapshot():
    from recent_markets import MarketRefreshError, recent_snapshot
    try:
        return recent_snapshot()
    except MarketRefreshError as error:
        raise MarketUnavailable(str(error)) from None


def make_server(port=4179, config_path=CONFIG, exchange_token=exchange, market_snapshot=load_market_snapshot):
    server = ThreadingHTTPServer(("127.0.0.1", port), partial(Handler, directory=str(ROOT)))
    server.config_path = config_path
    server.exchange_token = exchange_token
    server.market_snapshot = market_snapshot
    return server


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port", type=int, default=4179)
    args = parser.parse_args()
    with make_server(port=args.port) as server:
        print(f"Freso Field listening at http://127.0.0.1:{server.server_port}/", flush=True)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass
