"""Read-only dashboard for the lever task GUI's serial.log. Python 3.10+."""

import argparse
from base64 import b64encode
from datetime import datetime
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from ipaddress import IPv4Address
import json
from pathlib import Path
import secrets
import threading
import time
import webbrowser

from watcher import Watcher

DATA_ROOT = Path(r"D:\Data\JJM\HeadFixedLeverPress")
ASSETS = Path(__file__).with_name("static")
ROUTES = {
    "/": ("index.html", "text/html; charset=utf-8"),
    "/app.css": ("app.css", "text/css; charset=utf-8"),
    "/app.js": ("app.js", "text/javascript; charset=utf-8"),
    "/icon.svg": ("icon.svg", "image/svg+xml"),
    "/manifest.webmanifest": ("manifest.webmanifest", "application/manifest+json"),
}


def log_time(stamp):
    """Try common MATLAB datetime display formats in the rig's local timezone."""
    if stamp:
        for fmt in ("%d-%b-%Y %H:%M:%S", "%Y-%m-%d %H:%M:%S", "%Y-%m-%dT%H:%M:%S"):
            try:
                return datetime.strptime(stamp.partition(".")[0], fmt)
            except ValueError:
                pass
    return None


def add_timing(status):
    # Use serial timestamps, not the time a browser happened to request the data.
    s = status.get("session") or {}
    start, last, stop = (log_time(s.get(key)) for key in ("started_at", "last_at", "ended_at"))
    end = stop or last
    status["span"] = int((end - start).total_seconds()) if start and end and end >= start else None
    status["age"] = max(0, int((datetime.now() - last).total_seconds())) if last else None


class Dashboard(ThreadingHTTPServer):
    """Serialize reads across browsers. No disk activity while nobody is viewing."""

    def __init__(self, address, source, *, preview=None):
        self.source = source
        self.preview = preview
        self.recording = None
        self.password = None
        if preview is not None and not IPv4Address(address[0]).is_loopback:
            self.password = secrets.token_hex(8)
        self.lock = threading.Lock()
        self.last_read = float("-inf")
        self.assets = {url: (mime, (ASSETS / file).read_bytes())
                       for url, (file, mime) in ROUTES.items()}
        super().__init__(address, Handler)

    def status(self):
        with self.lock:
            if time.monotonic() - self.last_read >= 0.5:
                data = self.source.poll()
                if self.preview is not None:
                    self.recording = self.source.recording
                    data["video"] = self.recording[0] if self.recording else None
                add_timing(data)
                self.payload = json.dumps(data, allow_nan=False).encode()
                self.last_read = time.monotonic()
            return self.payload

    def frame(self, session_id):
        # Reuse the server-selected session. A browser can never name a file.
        self.status()
        with self.lock:
            target = self.recording
        if not target or session_id != target[0]:
            return None, "Session changed. Waiting for updated data.", None
        # Do not block the log reader on image decoding.
        result = self.preview.sample(target[1])
        with self.lock:
            if self.recording != target:
                return None, "Session changed. Waiting for updated data.", None
        return result


class Handler(BaseHTTPRequestHandler):
    server_version = "LeverMonitor"
    sys_version = ""

    def log_request(self, *args):
        pass  # Don't print every phone refresh or log client-provided paths.

    def do_HEAD(self):
        self.do_GET()

    def do_GET(self):
        # Only serve bundled resources and the current summary. No client file selection.
        host = self.headers.get("Host", "").lower().partition(":")[0]
        allowed = {self.server.server_address[0]}
        if "127.0.0.1" in allowed:
            allowed.add("localhost")
        if host not in allowed:
            self.send_error(403, "Use the address printed by the monitor")
            return
        if self.server.password:
            expected = b"Basic " + b64encode(f"viewer:{self.server.password}".encode())
            supplied = self.headers.get("Authorization", "").encode("latin-1")
            if not secrets.compare_digest(supplied, expected):
                self.send_response(401)
                self.send_header("WWW-Authenticate", 'Basic realm="Lever Monitor"')
                self.send_header("Cache-Control", "no-store")
                self.send_header("Content-Length", "0")
                self.end_headers()
                return
        url = self.path.partition("?")[0]
        frame_age = None
        if url == "/api/status":
            mime, content = "application/json; charset=utf-8", self.server.status()
        elif url == "/api/frame.jpg" and self.server.preview is not None:
            content, message, frame_age = self.server.frame(self.headers.get("X-Session"))
            if content is None:
                mime, content = "application/json", json.dumps({"message": message}).encode()
            else:
                mime = "image/jpeg"
        elif url in self.server.assets:
            mime, content = self.server.assets[url]
        else:
            self.send_error(404)
            return
        self.send_response(200)
        self.send_header("Content-Type", mime)
        self.send_header("Content-Length", str(len(content)))
        self.send_header("Cache-Control", "no-store")
        if frame_age is not None:
            self.send_header("X-Frame-Unchanged-Seconds", str(int(frame_age)))
        self.send_header("Cross-Origin-Resource-Policy", "same-origin")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Content-Security-Policy",
                         "default-src 'self'; img-src 'self' blob:; object-src 'none'; frame-ancestors 'none'; base-uri 'none'")
        self.end_headers()
        if self.command != "HEAD":
            try:
                self.wfile.write(content)
            except (BrokenPipeError, ConnectionResetError):
                pass

    def setup(self):
        super().setup()
        self.connection.settimeout(10)


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    src = cli.add_mutually_exclusive_group()
    src.add_argument("--root", type=Path, default=DATA_ROOT,
                     help=f"GUI data folder to follow (default: {DATA_ROOT})")
    src.add_argument("--file", type=Path, help="pin a specific session's serial.log")
    src.add_argument("--demo", action="store_true", help="simulate a session in memory")
    cli.add_argument("--video", action="store_true",
                     help="allow on-demand JPEG previews from the session AVI (requires Pillow)")
    cli.add_argument("--host", default="127.0.0.1", type=IPv4Address,
                     help="local IPv4 address to listen on (default: 127.0.0.1)")
    cli.add_argument("--port", type=int, default=8765)
    cli.add_argument("--open", action="store_true", help="open the dashboard in your browser")
    args = cli.parse_args()
    if not 1 <= args.port <= 65535:
        cli.error("Choose a port between 1 and 65535.")
    if args.host.is_unspecified or args.host.is_multicast:
        cli.error("Choose a specific address on this computer.")
    if args.file and args.file.name.lower() != "serial.log":
        cli.error("--file must point to a file named serial.log")
    preview = None
    if args.video:
        if args.demo:
            cli.error("Video requires a real session folder. Omit --demo or --video.")
        try:
            from video import Preview
        except ImportError:
            cli.error("Video requires Pillow. Run 'conda install pillow' in the active environment or omit --video.")
        preview = Preview()
        print("Video enabled. Viewers can request compressed snapshots from the selected session.")
    if args.demo:
        from demo import Demo
        source = Demo()
        print("Demo only. Simulated data, no files being monitored.")
    else:
        path = args.file or args.root
        source = Watcher(path)
        print(f"Watching {path} (read-only)")
    host = str(args.host)
    if not args.host.is_loopback and not args.video:
        print("Warning: No authentication or encryption. Anyone who can reach this address can view the session.")
    try:
        server = Dashboard((host, args.port), source, preview=preview)
    except OSError as exc:
        cli.error(f"Could not start the dashboard on {host}:{args.port}. {exc}")
    with server:
        if server.password:
            print("HTTP is unencrypted. Use a private encrypted connection such as Tailscale.")
            print(f"Username: viewer    Password for this run: {server.password}")
        url = f"http://{host}:{server.server_port}/"
        print(f"Open {url}  |  Press Ctrl+C to quit.", flush=True)
        if args.open:
            webbrowser.open(url)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass


if __name__ == "__main__":
    main()
