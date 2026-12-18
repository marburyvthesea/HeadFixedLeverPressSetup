import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from watcher import Watcher


class WatcherTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.file = self.root / "serial.log"

    def test_follow_complete_lines_only(self):
        watcher = Watcher(self.file)
        self.assertEqual(watcher.poll()["source"], "waiting")
        self.assertEqual(list(self.root.iterdir()), [])
        self.file.write_bytes(b"\xef\xbb\xbf01-Jan-2026 12:00:00\tACK_TASK,IMMEDIATE\r\n\nACK_START\r")
        self.assertEqual(watcher.poll()["session"]["mode"], "IMMEDIATE")
        self.assertEqual(watcher.poll()["session"]["state"], "setup")
        with self.file.open("ab") as stream:
            stream.write(b"\n01-Jan-2026 12:00:01\tPRESS,1,1,1,42")
            stream.flush()
            self.assertEqual(watcher.poll()["session"]["presses"], [0, 0])
            stream.write(b"\n")
            stream.flush()
            data = watcher.poll()
            self.assertEqual(data["session"]["last_at"], "01-Jan-2026 12:00:01")
            self.assertEqual(data["session"]["presses"], [1, 0])
            self.assertEqual(data, watcher.poll())
        self.assertEqual(list(self.root.iterdir()), [self.file])

    def test_poll_only_feeds_new_complete_records(self):
        watcher = Watcher(self.root)
        self.file.write_bytes(b"first\n" * 300 + b"sec")
        with patch("watcher.Session") as parser:
            watcher.poll()
            watcher.poll()
            self.assertEqual(parser.return_value.feed.call_count, 300)
            with self.file.open("ab") as out:
                out.write(b"ond\r\n")
            watcher.poll()
            self.assertEqual(parser.return_value.feed.call_count, 301)
            parser.return_value.feed.assert_called_with("second")

    def test_auto_follow_uses_folder_timestamp_and_resets(self):
        watcher = Watcher(self.root)
        self.assertEqual(watcher.poll()["source"], "waiting")
        older = self.root / "z_20260101_123456_010"
        newer = self.root / "a_b_2_20260101_123456_011"
        older.mkdir()
        newer.mkdir()
        (older / "serial.log").write_bytes(b"ACK_TASK,RI\nACK_START\n")
        self.assertEqual(watcher.poll()["mouse"], "z")
        (newer / "serial.log").touch()
        (older / "serial.log").touch()
        data = watcher.poll()
        self.assertEqual(data["folder"], newer.name)
        self.assertEqual(data["mouse"], "a_b_2")
        self.assertEqual(data["session"]["state"], "setup")
        self.assertEqual(Watcher(newer).poll(), data)
        self.assertEqual(Watcher(older / "serial.log").poll()["mouse"], "z")

    def test_rewritten_truncated_and_replaced_log(self):
        watcher = Watcher(self.root)
        self.file.write_bytes(b"ACK_TASK,RI\nACK_START\n")
        self.assertEqual(watcher.poll()["session"]["mode"], "RI")
        self.file.write_bytes(b"ACK_TASK,WINDOW\nACK_START\n")
        self.assertEqual(watcher.poll()["session"]["mode"], "WINDOW")
        self.file.write_bytes(b"")
        self.assertIsNone(watcher.poll()["session"]["mode"])
        suffix = b"ACK_START\n" + b"\n" * 2048
        self.file.write_bytes(b"ACK_TASK,RI\n" + suffix)
        self.assertEqual(watcher.poll()["session"]["mode"], "RI")
        self.file.write_bytes(b"ACK_TASK,CRF\n" + suffix)
        self.assertEqual(watcher.poll()["session"]["mode"], "CRF")
        replacement = self.root / "replacement"
        replacement.write_bytes(b"ACK_TASK,VI\n" + suffix)
        os.replace(replacement, self.file)
        self.assertEqual(watcher.poll()["session"]["mode"], "VI")

    def test_retries_sharing_errors_and_missing_file(self):
        self.file.write_bytes(b"ACK_TASK,RI\nACK_START\n")
        watcher = Watcher(self.file)
        with patch("watcher.open", side_effect=PermissionError(str(self.root))):
            failure = watcher.poll()
        self.assertEqual(failure["source"], "unavailable")
        self.assertNotIn(str(self.root), str(failure))
        self.assertEqual(watcher.poll()["session"]["state"], "started")
        self.file.unlink()
        self.assertEqual(watcher.poll()["source"], "waiting")

    def test_oversized_fragment_does_not_inject_a_partial_record(self):
        self.file.write_bytes(b"x" * 131072 + b"ACK_TASK,RI")
        watcher = Watcher(self.file)
        self.assertIsNotNone(watcher.poll()["message"])
        with self.file.open("ab") as out:
            out.write(b"\nACK_TASK,VI\nACK_START\n")
        self.assertEqual(watcher.poll()["session"]["mode"], "VI")

    def test_no_unrelated_files_or_symlinks(self):
        other = self.root / "private.txt"
        other.write_bytes(b"ACK_TASK,RI\n")
        self.assertEqual(Watcher(other).poll()["source"], "unavailable")
        try:
            self.file.symlink_to(other)
        except (OSError, NotImplementedError):
            self.skipTest("Cannot create symbolic links")
        self.assertEqual(Watcher(self.root).poll()["source"], "unavailable")
        self.file.unlink()
        other_dir = self.root / "other"
        other_dir.mkdir()
        (other_dir / "serial.log").write_bytes(b"ACK_TASK,RI\n")
        folder_link = self.root / "m_20260101_123456_000"
        folder_link.symlink_to(other_dir, target_is_directory=True)
        self.assertEqual(Watcher(self.root).poll()["source"], "waiting")
        self.assertEqual(Watcher(folder_link / "serial.log").poll()["source"], "unavailable")
