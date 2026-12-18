"""Read complete MATLAB serial.log lines emitted by LeverPress-GUI-CRF-complete."""

import re
from collections import deque

BATCH = {"TRIAL", "WINDOW", "RI", "CRF"}
TASKS = BATCH | {"IMMEDIATE", "OMISSION", "VI"}


def check(valid):
    if not valid:
        raise ValueError("invalid protocol record")


def uint(field):
    check(0 < len(field) <= 10 and field.isascii() and field.isdecimal())
    number = int(field)
    check(number < 2**32)
    return number


class Session:
    """One GUI session folder. Times are MATLAB's local receipt times."""

    def __init__(self):
        self.mode = self.active = self.error = self.current = None
        self.state = "setup"
        self.started_at = self.last_at = self.ended_at = None
        self.presses = [0, 0]
        self.rewards = self.completed = self.aborted = self.dropped = 0
        self.reward_limit = self.duration_ms = self.qualifying = 0
        self.earned = self.cancelled = self.resets = 0
        self.warnings = []
        self._recent = deque(maxlen=20)
        self._history = deque(maxlen=60)
        self._started = self._stopped = False
        self._batch = self._counts = None
        self._last_index = self._last_press = self._last_reward = 0
        self._omission_ms = [None, None]
        self._vi_pending = {}

    def snapshot(self):
        result = {key: value for key, value in vars(self).items() if not key.startswith("_")}
        return dict(result, presses=self.presses.copy(), warnings=self.warnings.copy(),
                    recent=[event.copy() for event in self._recent],
                    history=[row.copy() for row in self._history])

    def _event(self, text):
        self._recent.appendleft({"time": self.last_at, "text": text})

    def _warn(self, message):
        if message not in self.warnings:
            self.warnings.append(message)

    def _row(self, index, l1=0, l2=0, rewards=0):
        if index != self._last_index + 1:
            self._warn("Some records are missing. Totals may be incomplete.")
        self._last_index = index
        self._history.append(dict(index=index, l1=l1, l2=l2, rewards=rewards))

    def feed(self, line: str):
        stamp, separator, payload = line.partition("\t")
        if not separator:  # Also support bare controller records for replay.
            stamp, payload = "", line
        payload = payload.strip()
        if not payload:
            return
        self.last_at = stamp[:64] or None
        kind, *args = payload.split(",")
        try:
            self._process(kind, args)
        except ValueError:
            self._warn("Skipped a malformed or inconsistent record. Check serial.log.")

    def _process(self, kind, args):
        if kind == "ERROR" or (kind == "READY" and self._started):
            code = args[0] if args and re.fullmatch(r"[A-Z0-9_]{1,48}", args[0]) else ""
            self.error = "Controller reset" if kind == "READY" else f"Controller error {code}".strip()
            self.state = "error"
            self._event(self.error)
        elif not self._started:
            # Connection sends STOP and can recover an earlier animal's retained
            # trial, including a valid ACK_BATCH. None of it belongs here.
            if kind == "ACK_TASK":
                mode, = args
                check(mode in TASKS)
                self.mode = mode
            elif kind == "ACK_ACTIVE":
                active, = args
                check(active in ("LEVER1", "LEVER2", "BOTH"))
                self.active = active
            elif kind == "ACK_OMISSION_LIMITS" and self.mode == "OMISSION":
                self.reward_limit, self.duration_ms = map(uint, args)
            elif kind == "ACK_START":
                check(not args and self.mode in TASKS)
                self._started = True
                self.state = "started"
                self.started_at = self.last_at
                self.current = 1 if self.mode in BATCH else None
                self._event("Session started")
        elif kind == "ACK_STOP":
            check(not args)
            if not self._stopped:
                self._stopped = True
                self.state = "error" if self.error else "stopped"
                self.current = None
                self.ended_at = self.last_at
                self._event("Stop acknowledged")
        elif self.mode in BATCH:
            # A STOP during a trial is acknowledged *before* final batch readout.
            self._buffered(kind, args)
        elif not self._stopped:
            if self.mode == "IMMEDIATE" and kind == "PRESS":
                index, lever, reward, _ = map(uint, args)
                check(index > 0 and lever in (1, 2) and reward in (0, 1))
                if index > self._last_index:
                    self._row(index, int(lever == 1), int(lever == 2), reward)
                    self.completed += 1
                    self.presses[lever - 1] += 1
                    self.rewards += reward
                    self._event(f"Press {index} · Lever {lever}" + (" · Reward" if reward else ""))
            elif self.mode == "OMISSION":
                self._omission(kind, args)
            elif self.mode == "VI":
                self._vi(kind, args)

    def _buffered(self, kind, args):
        if kind == "ACK_CONTINUE" and not self._stopped:
            last, = map(uint, args)
            check(last == self._last_index)
            self.current = last + 1
        elif kind == "BATCH_READY":
            index, stored, dropped, done, reward, acked = map(uint, args)
            check(index > 0 and stored <= 1024 and reward <= done <= 1 and acked <= 1)
            if not acked and index > self._last_index:
                self._batch = (index, stored, dropped, done, reward)
                self._counts = None
        elif kind == "COUNTS":
            index, l1, l2, active = map(uint, args)
            check(self._batch is not None and index == self._batch[0])
            check(l1 + l2 == self._batch[1] + self._batch[2] and active <= l1 + l2)
            self._counts = (l1, l2, active)
        elif kind == "ACK_BATCH":
            index, = map(uint, args)
            if index <= self._last_index:
                return
            check(self._batch is not None and index == self._batch[0] and self._counts is not None)
            _, _, dropped, done, reward = self._batch
            l1, l2, active = self._counts
            check(reward == (done and active > 0))
            # COUNTS includes even the press whose timestamp overflowed.
            # PRESS_DATA pages are a second representation of the same presses.
            self._row(index, l1, l2, reward)
            self.presses[0] += l1
            self.presses[1] += l2
            self.qualifying += active
            self.rewards += reward
            self.completed += done
            self.aborted += 1 - done
            self.dropped += dropped
            if dropped:
                self._warn("The controller dropped press timestamps. Lever totals include these presses.")
            self._batch = self._counts = self.current = None
            outcome = "Aborted" if not done else ("Reward" if reward else "No reward")
            unit = "Cycle" if self.mode == "CRF" else "Trial"
            self._event(f"{unit} {index} · L1 {l1} · L2 {l2} · {outcome}")

    def _interval_press(self, lever):
        check(self.current is not None and lever in (1, 2))
        self.presses[lever - 1] += 1
        self._history[-1][f"l{lever}"] += 1

    def _omission(self, kind, args):
        if kind == "INTERVAL_START":
            index, _ = map(uint, args)
            if index > self._last_index:
                self._row(index)
                self.current = index
                self._omission_ms = [None, None]
        elif kind == "OMISSION_PRESS":
            # The subsequent LEVER_PRESS is the legacy duplicate of a reset.
            index, lever, ms = map(uint, args)
            check(index == self.current and lever in (1, 2))
            if self._omission_ms[lever - 1] != ms:
                self._interval_press(lever)
                self._omission_ms[lever - 1] = ms
                self._event(f"Interval {index} · Lever {lever} pressed")
        elif kind == "REWARD":
            index, = map(uint, args)
            check(index == self.current)
            if not self._history[-1]["rewards"]:
                self.rewards += 1
                self._history[-1]["rewards"] = 1
        elif kind == "INTERVAL_END":
            index, outcome, count = args
            check(uint(index) == self.current and outcome in ("REWARD", "RESET", "ABORT"))
            row = self._history[-1]
            if uint(count) != row["l1"] + row["l2"] or row["rewards"] != (outcome == "REWARD"):
                self._warn("Interval totals disagree with the recorded events.")
            self.resets += outcome == "RESET"
            self.aborted += outcome == "ABORT"
            self.completed += outcome != "ABORT"
            self._event(f"Interval {index} · {outcome.title()}")
            self.current = None
        elif kind == "OMISSION_STOP":
            reason, = args
            check(reason in ("REWARD_LIMIT", "TIME_LIMIT"))
            self._event(reason.replace("_", " ").capitalize() + " reached")

    def _vi(self, kind, args):
        if kind == "VI_CYCLE":
            cycle, _, _ = map(uint, args)
            if cycle > self._last_index:
                self.completed += self.current is not None
                self._row(cycle)
                self.current = cycle
        elif kind == "VI_PRESS":
            index, lever, phase, cycle, ms = args
            index, lever, cycle, ms = map(uint, (index, lever, cycle, ms))
            check(cycle == self.current and phase in ("REWARD", "EARLY", "LATE", "TIMEOUT", "UNSELECTED"))
            if index <= self._last_press:
                return
            self._interval_press(lever)
            if index != self._last_press + 1:
                self._warn("Missing VI press records. Totals may be incomplete.")
            self._last_press = index
            if phase == "REWARD":
                self.earned += 1
                if len(self._vi_pending) >= 4:  # viRewardCapacity in the GUI sketch
                    self._warn("Missing VI reward records. Totals may be incomplete.")
                    del self._vi_pending[next(iter(self._vi_pending))]
                self._vi_pending[index] = (cycle, ms)
            label = "Earned" if phase == "REWARD" else phase.title()
            self._event(f"Cycle {cycle} · Lever {lever} · {label}")
        elif kind == "VI_REWARD":
            number, press, cycle, ms, _ = map(uint, args)
            if number <= self._last_reward:
                return
            check(self._vi_pending.get(press) == (cycle, ms))
            del self._vi_pending[press]
            self._last_reward = number
            self.rewards += 1
            # A delayed valve command can arrive after the next cycle starts.
            for row in reversed(self._history):
                if row["index"] == cycle:
                    row["rewards"] = 1
                    break
            self._event(f"Cycle {cycle} · Reward commanded")
        elif kind == "VI_REWARD_CANCELLED":
            press, cycle, ms = map(uint, args)
            check(self._vi_pending.get(press) == (cycle, ms))
            del self._vi_pending[press]
            self.cancelled += 1
            self._event(f"Cycle {cycle} · Reward cancelled")
        elif kind == "VI_END":
            cycle, _, presses, earned, rewards, cancelled = map(uint, args)
            check(self.current == cycle)
            if (presses, earned, rewards, cancelled) != (sum(self.presses), self.earned,
                                                         self.rewards, self.cancelled):
                self._warn("VI summary disagrees with the recorded events.")
            self.aborted += 1  # The final cycle is partial, as in runLiveLeverSession.
            self.current = None
