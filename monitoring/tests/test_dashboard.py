"""Exercise the same HTTP paths as the dashboard with local, synthetic logs."""

from base64 import b64encode
from http.client import HTTPConnection
import json
from pathlib import Path
import tempfile
import threading
import unittest
from unittest.mock import ANY, Mock, patch

from demo import Demo
from monitor import Dashboard, ROUTES, add_timing
from watcher import Watcher


class DashboardTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.server = Dashboard(("127.0.0.1", 0), Watcher(self.root))
        worker = threading.Thread(target=self.server.serve_forever, args=(0.02,), daemon=True)
        worker.start()
        self.addCleanup(self.server.server_close)
        self.addCleanup(self.server.shutdown)

    def fetch(self, path, expected=200, method="GET", headers=None):
        connection = HTTPConnection(*self.server.server_address, timeout=3)
        try:
            connection.request(method, path, headers=headers or {})
            response = connection.getresponse()
            self.assertEqual(response.status, expected)
            if expected == 200:
                self.assertEqual(response.getheader("Cache-Control"), "no-store")
            return response.read()
        finally:
            connection.close()

    def read(self):
        self.server.last_read = float("-inf")  # Simulate successive polling intervals.
        return json.loads(self.fetch("/api/status"))

    def test_progress_switch_and_read_only_access(self):
        self.assertEqual(self.read()["source"], "waiting")
        a = self.root / "m_a_20260518_123012_016"
        a.mkdir()
        log = a / "serial.log"
        log.write_bytes(b"18-May-2026 12:30:12\tACK_TASK,IMMEDIATE\r\n"
                        b"18-May-2026 12:30:12\tACK_ACTIVE,LEVER2\r\n"
                        b"18-May-2026 12:30:13\tACK_START\r\n"
                        b"18-May-2026 12:30:19\tPRESS,1,2,1,")
        self.assertEqual(self.read()["session"]["presses"], [0, 0])
        with log.open("ab") as writer:
            writer.write(b"6000\r\n18-May-2026 12:30:25\tACK_STOP\r\n")
            writer.flush()
            before = log.read_bytes()
            data = self.read()
            self.assertEqual(data["mouse"], "m_a")
            self.assertEqual(data["span"], 12)
            self.assertEqual(data["session"]["state"], "stopped")
            self.assertEqual(data["session"]["rewards"], 1)
            self.assertEqual(data["session"]["presses"], [0, 1])
            self.assertEqual(self.read(), data | {"age": ANY})
            self.assertEqual(log.read_bytes(), before)
        b = self.root / "b_20260518_124012_001"
        b.mkdir()
        (b / "serial.log").write_bytes(b"ACK_TASK,CRF\nACK_START\n")
        data = self.read()
        self.assertEqual(data["mouse"], "b")
        self.assertEqual(data["session"]["rewards"], 0)
        self.assertIsNone(data["span"])
        self.assertNotIn(str(self.root), str(data))

    def test_only_dashboard_routes(self):
        for url in ROUTES:
            self.assertTrue(self.fetch(url))
        self.assertEqual(self.fetch("/", method="HEAD"), b"")
        for path in ["/serial.log", "/monitor.py", "/../.git/config", "/static/", "/api/frame.jpg"]:
            self.fetch(path, 404)
        self.fetch("/api/status", 501, method="POST")
        self.fetch("/api/status", 403, headers={"Host": "example.org"})

    def test_frames_only_for_selected_session(self):
        self.server.preview = preview = Mock()
        preview.sample.return_value = (b"thumbnail", None, 0.25)
        a = self.root / "m_test_20260605_122012_999"
        a.mkdir()
        log = a / "serial.log"
        log.write_bytes(b"ACK_TASK,CRF\nACK_START\n")
        token = self.read()["video"]
        headers = {"X-Session": token}
        self.fetch("/api/frame.jpg?file=other.avi")
        self.fetch("/api/frame.jpg", headers={"X-Session": "../other"})
        preview.sample.assert_not_called()
        self.assertEqual(self.fetch("/api/frame.jpg", headers=headers), b"thumbnail")
        preview.sample.assert_called_once_with(a / "m_test_T.avi")
        # A replacement log and a new session each invalidate old requests.
        log.write_bytes(b"")
        new_token = self.read()["video"]
        self.assertNotEqual(token, new_token)
        b = self.root / "b_20260605_123012_000"
        b.mkdir()
        (b / "serial.log").touch()
        self.assertNotEqual(new_token, self.read()["video"])
        mismatch = self.fetch("/api/frame.jpg", headers={"X-Session": new_token})
        self.assertIn("message", json.loads(mismatch))
        self.fetch("/api/frame.jpg", headers=headers)
        self.assertEqual(preview.sample.call_count, 1)
        self.fetch("/m_test_T.avi", 404)

    def test_no_video_from_unrelated_paths(self):
        self.server.preview = Mock()
        (self.root / "serial.log").touch()
        (self.root / "unrelated_T.avi").touch()
        self.assertIsNone(self.read()["video"])
        self.fetch("/api/frame.jpg")
        self.server.preview.sample.assert_not_called()

    def test_network_preview_requires_password_for_every_route(self):
        # Exercise the network configuration without opening an external port.
        with patch.object(Dashboard, "server_bind"), patch.object(Dashboard, "server_activate"):
            with Dashboard(("192.168.1.5", 0), Watcher(self.root), preview=Mock()) as remote:
                self.assertTrue(remote.password)
                self.server.password = remote.password
        credential = b64encode(f"viewer:{self.server.password}".encode()).decode()
        for url in ("/", "/api/status", "/api/frame.jpg", "/app.js"):
            self.fetch(url, 401)
            self.fetch(url, 401, method="HEAD", headers={"Authorization": "Basic wrong"})
        self.assertTrue(self.fetch("/", headers={"Authorization": f"Basic {credential}"}))

    def test_demo(self):
        self.server.source = Demo()
        data = self.read()
        self.assertTrue(data["demo"])
        self.assertEqual(data["session"]["mode"], "WINDOW")
        self.assertGreater(data["session"]["completed"], 0)
        self.assertEqual(data["session"]["warnings"], [])
        self.assertEqual(list(self.root.iterdir()), [])

    def test_unrecognized_log_times_are_not_invented(self):
        data = {"session": {"started_at": "unrecognized", "last_at": "12:34:56"}}
        add_timing(data)
        self.assertIsNone(data["span"])
        self.assertIsNone(data["age"])
