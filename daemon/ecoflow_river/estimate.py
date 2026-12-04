"""Time-left estimate from the advertised battery percentage (no account needed).

The station broadcasts its % in whole steps. The moments when the value changes are
known, so the rate is the number of steps over the time they took. From the rate and
the time since the last step follows the time to empty (or to full while charging).

Pitfalls handled:
  * suspend: the clock is CLOCK_BOOTTIME, which keeps running while asleep
  * gaps (phone connected, out of range): a jump of several % or a long silence makes
    the step moments unknown, so the history starts over
  * changing load: only the last hour counts, and an overdue step lowers the rate at
    once instead of waiting for the next step
"""

from __future__ import annotations

import time
from typing import List, Optional, Tuple

WINDOW = 3600        # seconds of step history used for the rate
MAX_GAP = 300        # silence longer than this makes the next step moment unknown
MAX_MINUTES = 5998   # the widget treats 5999 as "no estimate", like the firmware


def now() -> float:
    """Seconds since boot, including suspend."""
    return time.clock_gettime(time.CLOCK_BOOTTIME)


class RateEstimator:
    def __init__(self) -> None:
        self.steps: List[Tuple[float, int]] = []   # (moment of the change, new %)
        self.direction = 0                         # -1 discharging, +1 charging
        self.last_soc: Optional[int] = None
        self.last_seen = 0.0

    def reset(self) -> None:
        self.steps = []
        self.direction = 0

    def update(self, soc: int, t: Optional[float] = None) -> None:
        t = now() if t is None else t
        prev, gap = self.last_soc, t - self.last_seen
        self.last_soc, self.last_seen = soc, t
        if prev is None or soc == prev:
            return
        delta = soc - prev
        direction = 1 if delta > 0 else -1
        if abs(delta) > 1 or gap > MAX_GAP or direction != self.direction:
            # the moment of this step is uncertain or the direction flipped: start over
            self.steps = [(t, soc)]
            self.direction = direction
            return
        self.steps.append((t, soc))
        # keep the last hour, but never fewer than two steps
        while len(self.steps) > 2 and t - self.steps[0][0] > WINDOW:
            self.steps.pop(0)

    def rate(self, t: Optional[float] = None) -> Optional[float]:
        """Percent per second, or None until two steps in one direction were seen."""
        if len(self.steps) < 2:
            return None
        t = now() if t is None else t
        t0, soc0 = self.steps[0]
        t1, soc1 = self.steps[-1]
        done = abs(soc1 - soc0)
        span = t1 - t0
        if span <= 0:
            return None
        # the next step is overdue: the load dropped, count the waiting time too
        if t - t1 > span / done:
            span = t - t0
        return done / span

    def anchor(self) -> Optional[dict]:
        """Inputs for the widget, fixed between steps (so devices.json is not rewritten
        every tick): % at the last step, its wall-clock time, steps and their span."""
        if len(self.steps) < 2:
            return None
        t0, soc0 = self.steps[0]
        t1, soc1 = self.steps[-1]
        if t1 <= t0:
            return None
        return {
            "est_soc": soc1,
            "est_at": int(time.time() - (now() - t1)),
            "est_steps": abs(soc1 - soc0),
            "est_span": int(round(t1 - t0)),
            "est_dir": "down" if self.direction < 0 else "up",
        }

    def snapshot(self, t: Optional[float] = None) -> Optional[Tuple[float, float, str]]:
        """(current % estimate, rate in %/min, "down"|"up"), or None without a rate.

        The widget turns this into minutes itself, down to its own reserve level.
        """
        t = now() if t is None else t
        r = self.rate(t)
        if r is None or not self.steps:
            return None
        t1, soc1 = self.steps[-1]
        # the % changed at t1; since then about r*(t - t1) more has gone (or come)
        moved = min(1.0, r * (t - t1))
        pct = soc1 - moved if self.direction < 0 else soc1 + moved
        return round(pct, 2), round(r * 60, 4), "down" if self.direction < 0 else "up"

    def minutes_left(self, reserve: float = 0, t: Optional[float] = None) -> Optional[int]:
        """Minutes down to `reserve` % (discharging) or up to 100 % (charging)."""
        snap = self.snapshot(t)
        if snap is None:
            return None
        pct, rate, direction = snap
        left = 100 - pct if direction == "up" else pct - reserve
        if left <= 0:
            return 0
        return min(MAX_MINUTES, int(round(left / rate)))
