"""Follow a single MATLAB serial.log or the latest GUI session, read-only."""

import os
import re
import secrets
import stat
from pathlib import Path

from protocol import Session


# Both GUI runners use <mouseID>_<yyyyMMdd_HHmmss_SSS>, even for IDs with "_".
_FOLDER = re.compile(r"([a-zA-Z0-9_-]+)_([0-9]{8}_[0-9]{6}_[0-9]{3})")
_MAX_LINE = 65536
_PROBE = 512


def _checked(path, kind):
    info = path.lstat()
    # Reject Windows junctions as well as ordinary symbolic links.
    if not kind(info.st_mode) or (
        getattr(info, "st_file_attributes", 0) & stat.FILE_ATTRIBUTE_REPARSE_POINT
    ):
        raise OSError("Unexpected file type or link")
    return info


def _open_read_only(path, flags):
    return os.open(path, flags | getattr(os, "O_NOFOLLOW", 0) | getattr(os, "O_NONBLOCK", 0))


class Watcher:
    """Poll from one thread. Never hold a file open between polls."""

    def __init__(self, path: Path):
        path = Path(path).expanduser().absolute()
        self._file = path if path.name.lower() == "serial.log" else None
        self.root = path.parent if self._file else path
        self._identity = None
        self.recording = None

    def _locate(self):
        _checked(self.root, stat.S_ISDIR)
        direct = self._file or self.root / "serial.log"
        try:
            return direct, _checked(direct, stat.S_ISREG)
        except FileNotFoundError:
            if self._file:
                raise

        # Only enumerate the first level. Order by the GUI timestamp, not the
        # mouse ID or modified time of a copied/archived file. Stat just the
        # newest candidates, without opening every old session directory.
        with os.scandir(self.root) as entries:
            folders = [
                (match[2], entry.name)
                for entry in entries
                if (match := _FOLDER.fullmatch(entry.name)) and entry.is_dir(follow_symlinks=False)
            ]
        for _, name in sorted(folders, reverse=True):
            folder = self.root / name
            try:
                _checked(folder, stat.S_ISDIR)
                log = folder / "serial.log"
                return log, _checked(log, stat.S_ISREG)
            except FileNotFoundError:
                continue  # mkdir can precede fopen, or an archive was moved.
        raise FileNotFoundError

    def _read(self, stream, path, info):
        identity = (path, info.st_dev, info.st_ino)
        # Check the header and a small overlap in case the producer truncated
        # and rewrote past our cursor between polls. Windows can defer mtime.
        resume = identity == self._identity and info.st_size >= self._offset
        if resume and self._offset > _PROBE:
            resume = stream.read(_PROBE) == self._header
        if resume:
            stream.seek(self._offset - len(self._probe))
            resume = stream.read(len(self._probe)) == self._probe
        if not resume:
            self._identity = identity
            self._session = Session()
            self._session_id = secrets.token_hex(12)
            self._offset = 0
            self._header = self._probe = b""
            self._skipping = False
            self._warning = None
            stream.seek(0)

        while self._offset < info.st_size:
            line = stream.readline(_MAX_LINE)
            if not line.endswith(b"\n") and len(line) < _MAX_LINE:
                break  # Retry this fragment from its start on the next poll.
            self._offset += len(line)
            if len(self._header) < _PROBE:
                self._header = (self._header + line)[:_PROBE]
            self._probe = (self._probe + line)[-_PROBE:]
            if self._skipping or not line.endswith(b"\n"):
                self._skipping = not line.endswith(b"\n")
                self._warning = "Skipped an unusually long serial record."
                continue
            text = line.decode("utf-8-sig", errors="replace").rstrip("\r\n")
            if text.strip():
                self._session.feed(text)

    def poll(self) -> dict:
        self.recording = None
        empty = dict(folder=None, mouse=None, modified=None, session=None)
        try:
            path, expected = self._locate()
            with open(path, "rb", opener=_open_read_only) as stream:
                info = os.fstat(stream.fileno())
                if not os.path.samestat(info, expected):
                    raise OSError("File changed during open")
                self._read(stream, path, info)
        except FileNotFoundError:
            return dict(empty, source="waiting", message="Waiting for serial.log.")
        except OSError:
            return dict(empty, source="unavailable",
                        message="Cannot read the session folder or log. Retrying.")

        folder = path.parent.name
        match = _FOLDER.fullmatch(folder)
        if match:
            # Only the companion file in this GUI session can be previewed.
            self.recording = (self._session_id, path.with_name(match[1] + "_T.avi"))
        return dict(source="ok", folder=folder, mouse=match[1] if match else None,
                    modified=info.st_mtime, session=self._session.snapshot(),
                    message=self._warning)
