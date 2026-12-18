from io import BytesIO
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

try:
    from PIL import Image
except ImportError:
    Image = None
else:
    from video import Preview, _tail


def jpeg(level):
    result = BytesIO()
    Image.new("RGB", (640, 480), (level,) * 3).save(result, "JPEG")
    return result.getvalue()


@unittest.skipIf(Image is None, "Optional Pillow package is absent")
class VideoTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.path = Path(temp.name) / "mouse_T.avi"
        self.preview = Preview()
        clock = patch("video.time.monotonic", return_value=0.0)
        self.clock = clock.start()
        self.addCleanup(clock.stop)

    def assertFrame(self, level, age=0.0, path=None):
        result, message, elapsed = self.preview.sample(path or self.path)
        self.assertIsNone(message)
        self.assertAlmostEqual(elapsed, age)
        with Image.open(BytesIO(result)) as image:
            self.assertEqual((image.format, image.mode, image.size), ("JPEG", "L", (480, 360)))
            self.assertAlmostEqual(image.getpixel((0, 0)), level, delta=3)

    def assertUnavailable(self, path=None):
        result, message, elapsed = self.preview.sample(path or self.path)
        self.assertIsNone(result)
        self.assertIsNone(elapsed)
        self.assertTrue(message)
        self.assertNotIn(str(self.path.parent), message)

    def test_blank_header_and_partial_last_chunk(self):
        frame = jpeg(75)
        stream = (bytes(4096) + jpeg(220) + b"00dc" + len(frame).to_bytes(4, "little")
                  + frame + b"00db" + bytes(4) + jpeg(180)[:-2])
        self.path.write_bytes(stream)
        self.assertFrame(75)
        self.assertEqual(self.path.read_bytes(), stream)
        with self.path.open("ab") as out:
            out.write(b"\xff\xd9")
        self.clock.return_value = 0.5
        self.assertFrame(180)

    def test_rate_limit_and_age_shared_across_requests(self):
        self.path.write_bytes(jpeg(30))
        with patch("video._tail", wraps=_tail) as scan:
            self.assertFrame(30)
            with self.path.open("ab") as out:
                out.write(jpeg(30))
            self.clock.return_value = 0.3
            self.assertFrame(30, 0.3)
            self.assertEqual(scan.call_count, 1)
            self.clock.return_value = 0.5
            self.assertFrame(30)
            self.clock.return_value = 5
            self.assertFrame(30, 4.5)
            self.assertEqual(scan.call_count, 3)

    def test_zero_padding_and_invalid_newest_frame(self):
        with self.path.open("wb") as out:
            out.write(b"data" * 600000 + jpeg(110) + b"\xff\xd8\xff\xdaBAD\xff\xd9")
            out.truncate(8 * 1024 * 1024)
        self.assertFrame(110)

    def test_switch_truncate_replace_and_rewrite(self):
        self.path.write_bytes(jpeg(20))
        self.assertFrame(20)
        other = self.path.with_name("next_T.avi")
        self.assertUnavailable(other)
        other.write_bytes(jpeg(200) + bytes(4096))
        self.assertFrame(200, path=other)
        os.replace(other, self.path)
        self.assertFrame(200)
        self.path.write_bytes(jpeg(85))
        self.assertFrame(85)
        other.write_bytes(jpeg(140))
        os.replace(other, self.path)
        self.assertFrame(140)
        self.clock.return_value = 1.0
        self.path.write_bytes(jpeg(170))
        self.assertFrame(170)
        self.path.write_bytes(b"")
        self.assertUnavailable()

    def test_read_failure_clears_cached_image(self):
        self.path.write_bytes(jpeg(50))
        self.assertFrame(50)
        self.clock.return_value = 1
        with patch("video.open", side_effect=PermissionError(str(self.path))):
            self.assertUnavailable()
        self.assertUnavailable()
        self.clock.return_value = 2
        self.assertFrame(50, 2)
        self.path.unlink()
        self.assertUnavailable()

    def test_reject_links_and_non_files(self):
        self.assertUnavailable(self.path.parent)
        target = self.path.with_name("actual.avi")
        target.write_bytes(jpeg(180))
        try:
            self.path.symlink_to(target)
            folder = self.path.parent / "shortcut"
            folder.symlink_to(self.path.parent, target_is_directory=True)
        except OSError:
            self.skipTest("Symlinks unavailable")
        self.assertUnavailable()
        self.assertUnavailable(folder / target.name)

    @unittest.skipUnless(hasattr(os, "mkfifo"), "No FIFO support")
    def test_reject_fifo_before_open(self):
        os.mkfifo(self.path)
        with patch("video.open") as opened:
            self.assertUnavailable()
            opened.assert_not_called()
