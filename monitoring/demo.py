"""Simulate a buffered session in memory, using the same decoder as real logs."""

from datetime import datetime, timedelta
from random import Random
import time

from protocol import Session


class Demo:
    def __init__(self):
        self.session = Session()
        self.random = Random(117)
        self.started = time.monotonic()
        self.next_trial = 1
        self.offset_ms = 0
        self.start = datetime.now().replace(microsecond=0) - timedelta(seconds=36 * 16.25)
        for line in ("ACK_STOP", "BATCH_EMPTY", "ACK_TASK,WINDOW", "ACK_ACTIVE,LEVER2",
                     "ACK_TRIAL,15000,1000,500,4000", "ACK_WINDOW,1000,1000,12000,12000,117",
                     "ACK_PRESS_LOG,BATCH,1024,250", "ACK_START"):
            self._send(line)
        for _ in range(36):
            self._trial()
        self.first_offset = self.offset_ms

    def _send(self, record):
        stamp = self.start + timedelta(milliseconds=self.offset_ms)
        self.session.feed(f"{stamp:%d-%b-%Y %H:%M:%S}\t{record}")

    def _trial(self):
        n = self.next_trial
        start = 1000 + self.offset_ms
        rng = self.random
        times = sorted(rng.sample(range(100, 14900, 100), rng.randint(0, 8)))
        words = [2 * ms + int(rng.random() < 0.72) for ms in times]
        active = sum(w % 2 for w in words if 1000 <= w // 2 < 13000)
        self.offset_ms += 16250
        right = sum(w % 2 for w in words)
        self._send(f"BATCH_READY,{n},{len(words)},0,1,{int(active > 0)},0")
        self._send(f"META,{n},{start},{start + 15000}")
        self._send(f"COUNTS,{n},{len(words) - right},{right},{active}")
        self._send(f"WINDOW,{n},1000,13000")
        self._send(f"CONTEXT,{n},WINDOW,LEVER2,250")
        for i in range(0, len(words), 4):
            self._send(f"PRESS_DATA,{n},{i + 1}," + ",".join(map(str, words[i:i + 4])))
        self._send(f"ACK_BATCH,{n}")
        self._send(f"ACK_CONTINUE,{n}")
        self.next_trial += 1

    def poll(self):
        now_ms = (time.monotonic() - self.started) * 1000 + self.first_offset
        while self.offset_ms + 16250 <= now_ms:
            self._trial()
        return {"source": "ok", "session": self.session.snapshot(), "demo": True,
                "folder": f"M024_{self.start:%Y%m%d_%H%M%S}_000", "mouse": "M024",
                "message": None, "modified": None}
