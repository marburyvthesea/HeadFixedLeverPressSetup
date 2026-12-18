"""Read occasional JPEGs from a growing MATLAB Motion JPEG AVI. Requires Pillow."""

from io import BytesIO
import os
from pathlib import Path
import stat
import threading
import time

from PIL import Image

from watcher import _checked, _open_read_only


_WINDOW = 1024 * 1024
_BLOCK = 16384
_SOI, _EOI = b"\xff\xd8\xff", b"\xff\xd9"


def _tail(stream, size):
    """Read at most one MiB plus small probes for preallocated zero padding."""
    end = size
    if size > _WINDOW:
        stream.seek(size - _BLOCK)
        if not stream.read(_BLOCK).strip(b"\0"):
            # Estimate the end of contiguous data. The AVI header may be blank
            # while MATLAB records, so don't rely on RIFF lengths or an index.
            lo, hi = 0, size // _BLOCK
            while lo < hi:
                mid = (lo + hi) // 2
                stream.seek(mid * _BLOCK)
                if stream.read(_BLOCK).strip(b"\0"):
                    lo = mid + 1
                else:
                    hi = mid
            end = min(size, (lo + 2) * _BLOCK)
    start = max(0, end - _WINDOW)
    stream.seek(start)
    return start, stream.read(end - start)


def _candidates(data):
    """Newest first. Never borrow a following frame's end for a partial JPEG."""
    limit = len(data)
    for _ in range(20):
        i = data.rfind(_SOI, 0, limit)
        if i < 0:
            return
        if i >= 8 and data[i-8:i-6].isdigit() and data[i-6:i-4] in (b"dc", b"db"):
            length = int.from_bytes(data[i-4:i], "little")
            if 4 <= length <= limit - i and data[i+length-2:i+length] == _EOI:
                limit = i + length
        end = data.rfind(_EOI, i + 3, limit)
        if end >= 0 and data.find(b"\xff\xda", i + 3, end) >= 0:
            yield i, data[i:end+2]
        limit = i


def _thumbnail(jpeg):
    with Image.open(BytesIO(jpeg), formats=["JPEG"]) as image:
        if image.width * image.height > 8_000_000:
            raise ValueError("Unexpected frame dimensions")
        image.load()
        image.thumbnail((480, 360))
        output = BytesIO()
        image.convert("L").save(output, format="JPEG", quality=65)
        return output.getvalue()


class Preview:
    """Share one rate-limited preview across viewers, with no open file between reads."""

    def __init__(self):
        self._lock = threading.Lock()
        self._identity = self._frame = self._jpeg = self._message = None
        self._reported_size = self._size = 0
        self._last_read = float("-inf")

    def sample(self, path: Path) -> tuple[bytes | None, str | None, float | None]:
        with self._lock:
            now = time.monotonic()
            try:
                _checked(path.parent, stat.S_ISDIR)
                info = _checked(path, stat.S_ISREG)
                identity = (path, info.st_dev, info.st_ino)
                if identity != self._identity or info.st_size < self._reported_size:
                    self._identity = identity
                    self._frame = self._jpeg = None
                    self._last_read = float("-inf")
                self._reported_size = info.st_size
                if now - self._last_read >= 0.5:
                    self._last_read = now
                    self._refresh(path, info, now)
            except FileNotFoundError:
                self._identity = self._jpeg = None
                self._message = "Waiting for the session video."
            except OSError:
                self._jpeg = None
                self._message = "Cannot read the session video. Retrying."
            if self._jpeg is None:
                return None, self._message, None
            return self._jpeg, None, now - self._seen

    def _refresh(self, path, expected, now):
        with open(path, "rb", opener=_open_read_only) as stream:
            info = os.fstat(stream.fileno())
            if not os.path.samestat(info, expected) or not stat.S_ISREG(info.st_mode):
                raise OSError("File changed during open")
            # Windows metadata can lag the EOF visible on a live handle.
            size = stream.seek(0, os.SEEK_END)
            if size < self._size:
                self._frame = self._jpeg = None
            self._size = size
            start, data = _tail(stream, self._size)

        failures = 0
        for i, jpeg in _candidates(data):
            # Detect an in-place rewrite even when the frame offset is reused.
            frame = (start + i, hash(jpeg))
            if self._jpeg is not None and frame == self._frame:
                return
            try:
                self._jpeg = _thumbnail(jpeg)
            except (OSError, ValueError, SyntaxError, Image.DecompressionBombError):
                failures += 1
                if failures >= 4:
                    break
                continue
            if frame != self._frame:
                self._seen = now
                self._frame = frame
            return
        self._jpeg = None
        self._message = ("Cannot decode a video frame. Retrying." if failures
                         else "Waiting for a complete video frame.")
