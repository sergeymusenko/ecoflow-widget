"""The long-running service: tracks every River 2 station in range.

Per station:
  * no account linked     -> battery % from its advertisements (never connects)
  * account linked        -> telemetry every `interval` seconds (5..600, default 60):
                             below LIVE_BELOW it stays connected and publishes at that
                             rate, otherwise it polls: connect, collect, disconnect, sleep
  * account rejected      -> falls back to advertisements, never retried this run
                             (it is somebody else's station)

Power use is kept low on purpose, since the computer usually runs from the station:
the radio is idle between polls, scans stop as soon as the needed stations were
heard, the process only wakes every few seconds, and the state file is only
rewritten when something changed.

All stations go to one file, $XDG_RUNTIME_DIR/ecoflow-river/devices.json, which every
widget instance reads and picks its station from.
"""

from __future__ import annotations

import json
import logging
import time
from typing import Any, Dict, List, Optional

from . import __version__
from .ble import Advert, BleError, Bluez, Link, Scanner, cancel, every, later, run_loop
from .estimate import RateEstimator
from .config import DEVICES_FILE, config_stamp, load_config, write_json_atomic
from .protocol import AUTH_ADDR, AuthError, Session
from .river2 import MODELS, River2

log = logging.getLogger(__name__)

DEFAULT_INTERVAL = 60     # seconds between telemetry updates
MIN_INTERVAL, MAX_INTERVAL = 5, 600
LIVE_BELOW = 20           # faster than this: keep the connection instead of polling
PASSIVE_MIN = 30          # advert refresh: the station interval, but not more often
DISCOVERY_EVERY = 300     # look for new stations this often when nothing else scans
CONNECT_TIMEOUT = 40      # BLE connect + GATT discovery
STEP_TIMEOUT = 15         # each handshake step
COLLECT_MIN = 3           # poll: wait at least this long for the optional heartbeats
COLLECT_MAX = 12          # poll: give up waiting after this long
RETRY_SEC = 30            # after a failed connection
SILENCE_LIMIT = 60        # live mode: connected but quiet -> reconnect
ADVERT_FRESH = 30         # an advert this recent means the device path is valid
LOST_AFTER = 300          # not heard for this long -> "not_found"
SCAN_MAX = 10             # longest scan burst
TICK = 2                  # housekeeping period
HEARTBEAT_WRITE = 60      # rewrite devices.json at least this often
BT_RECHECK = 15           # while Bluetooth is off/missing, look again this often


def advert_soc(adv: Advert) -> Optional[int]:
    """Battery % broadcast in the advertisement (low 7 bits of the status byte)."""
    if adv.status_byte is None:
        return None
    soc = adv.status_byte & 0x7F
    return soc if soc <= 100 else None


class Station:
    def __init__(self, bz: Bluez, adv: Advert, user_id: str, interval: int) -> None:
        self.bz = bz
        self.user_id = user_id
        self.interval = interval
        self.serial = adv.serial
        self.telemetry = River2(adv.serial)
        self.adv = adv
        self.seen_mono = time.monotonic()
        self.seen_wall = time.time()

        # idle | connecting | handshake | streaming | sleeping | backoff
        self.state = "idle"
        self.message = ""
        self.auth_rejected = False
        self.next_due = 0.0          # monotonic time of the next connect / advert refresh
        self.polled_wall = 0.0       # wall time of the last complete telemetry
        self.snap: Dict[str, Any] = {}   # live mode: data published at `interval` rate
        self.snap_mono = 0.0
        self.snap_wall = 0.0
        self.last_data = 0.0
        self.collect_start = 0.0
        self.step = ""
        self.link: Optional[Link] = None
        self.session: Optional[Session] = None
        self._timer: Optional[int] = None
        self.last_soc = advert_soc(adv)
        self.trend: Optional[str] = None     # "up" | "down" from the advertised %
        self.estimator = RateEstimator()       # time left from the % step timing
        if self.last_soc is not None:
            self.estimator.update(self.last_soc)

    # ----------------------------------------------------------- adverts
    def heard(self, adv: Advert) -> None:
        soc = advert_soc(adv)
        if soc is not None and self.last_soc is not None and soc != self.last_soc:
            self.trend = "up" if soc > self.last_soc else "down"
        if soc is not None:
            self.last_soc = soc
            self.estimator.update(soc)
        self.adv = adv
        self.seen_mono = time.monotonic()
        self.seen_wall = time.time()
        if not self.connects:
            self.next_due = self.seen_mono + self.passive_interval

    @property
    def connects(self) -> bool:
        return bool(self.user_id) and not self.auth_rejected

    @property
    def live(self) -> bool:
        return self.state == "streaming"

    @property
    def passive_interval(self) -> int:
        return max(PASSIVE_MIN, self.interval)

    @property
    def polling(self) -> bool:
        return self.interval >= LIVE_BELOW

    def set_interval(self, seconds: int) -> None:
        if seconds == self.interval:
            return
        log.info("%s: update interval %ss", self.serial, seconds)
        self.interval = seconds
        self.snap_mono = 0.0
        if not self.connects:
            self.next_due = min(self.next_due, self.seen_mono + self.passive_interval)
        elif self.state == "sleeping":
            self.next_due = min(self.next_due, time.monotonic() + (seconds if self.polling else 0))
        elif self.live and self.polling:
            self._maybe_finish_poll()

    def due(self) -> bool:
        return self.state in ("idle", "sleeping", "backoff") and time.monotonic() >= self.next_due

    def advert_fresh(self) -> bool:
        return time.monotonic() - self.seen_mono < ADVERT_FRESH

    def needs_advert(self) -> bool:
        """Should the manager scan for this station right now?"""
        return self.due() and not (self.connects and self.advert_fresh())

    # -------------------------------------------------------- connection
    def connect(self) -> None:
        log.info("%s: connecting to %s (rssi %s)", self.serial, self.adv.address, self.adv.rssi)
        self.state, self.step, self.message = "connecting", "connect", ""
        self.session = Session(self.serial, self.user_id)
        self.telemetry.reset_seen()
        self.link = Link(self.bz, self.adv.path, self._ready, self._data, self._fail)
        self._arm(CONNECT_TIMEOUT)
        try:
            self.link.open(CONNECT_TIMEOUT)
        except Exception as e:  # noqa: BLE001 - D-Bus errors surface here synchronously
            self._fail(f"connect: {e}")

    def _arm(self, seconds: float) -> None:
        cancel(self._timer)
        self._timer = later(seconds, self._timeout)

    def _timeout(self) -> None:
        self._timer = None
        if self.step == "stream" and self.telemetry.has_core():
            self._finish_poll()
            return
        self._fail(f"timeout during {self.step}")

    def _send_step(self, step: str, frame: bytes) -> None:
        self.step = step
        self._arm(STEP_TIMEOUT)
        self.link.write(frame)

    def _ready(self) -> None:
        self.state = "handshake"
        self._send_step("public key exchange", self.session.hello())

    def _data(self, chunk: bytes) -> None:
        s = self.session
        try:
            if self.step == "public key exchange":
                if s.on_hello_reply(chunk):
                    self._send_step("session key", s.key_request())
            elif self.step == "session key":
                if s.on_key_reply(chunk):
                    self._send_step("auth status", s.auth_status())
            elif self.step == "auth status":
                for p in s.packets(chunk):
                    if p.src == AUTH_ADDR and p.cmd_set == 0x35:
                        self._send_step("authentication", s.auth_login())
                    else:
                        self.telemetry.feed(p)
            elif self.step == "authentication":
                for p in s.packets(chunk):
                    verdict = Session.check_auth_reply(p)
                    if verdict or (verdict is None and self.telemetry.feed(p)):
                        self._authenticated()
            elif self.step == "stream":
                for p in s.packets(chunk):
                    if self.telemetry.feed(p):
                        self.last_data = time.monotonic()
                        self.polled_wall = time.time()
                self._maybe_finish_poll()
        except AuthError as e:
            log.error("%s: authentication rejected: %s", self.serial, e)
            self.auth_rejected = True
            self._fail(f"Authentication rejected: {e}")
        except Exception as e:  # noqa: BLE001 - malformed data must not kill the loop
            self._fail(f"{type(e).__name__}: {e}")

    def _authenticated(self) -> None:
        if self.step == "stream":
            return
        self.step, self.state = "stream", "streaming"
        self.last_data = self.collect_start = time.monotonic()
        cancel(self._timer)
        self._timer = None
        if self.polling:
            self._arm(COLLECT_MAX)
        log.info("%s: authenticated", self.serial)

    def _maybe_finish_poll(self) -> None:
        if not self.polling:
            return
        t = self.telemetry
        elapsed = time.monotonic() - self.collect_start
        if t.has_all() or (t.has_core() and elapsed >= COLLECT_MIN):
            self._finish_poll()

    def _finish_poll(self) -> None:
        cancel(self._timer)
        self._timer = None
        if self.link is not None:
            link, self.link = self.link, None
            link.close()
        self.state, self.step, self.message = "sleeping", "", ""
        self.seen_mono, self.seen_wall = time.monotonic(), time.time()
        self.next_due = time.monotonic() + self.interval
        log.debug("%s: poll done (%s)", self.serial, ",".join(sorted(self.telemetry.seen)))

    def _fail(self, reason: str) -> None:
        cancel(self._timer)
        self._timer = None
        if self.link is not None:
            link, self.link = self.link, None
            link.close()
        if self.state != "backoff":
            log.warning("%s: %s", self.serial, reason)
        self.state, self.step, self.message = "backoff", "", reason
        self.next_due = time.monotonic() + (self.passive_interval if self.auth_rejected else RETRY_SEC)

    def watchdog(self) -> None:
        if self.live and not self.polling and time.monotonic() - self.last_data > SILENCE_LIMIT:
            self._fail(f"no telemetry for {SILENCE_LIMIT}s")

    def shutdown(self) -> None:
        if self.link is not None:
            self.link.close(wait=True)
            log.info("%s: disconnected", self.serial)

    # ------------------------------------------------------------ output
    def entry(self) -> Dict[str, Any]:
        has_poll = self.polled_wall > 0 and self.telemetry.has_core()

        if self.live and not self.polling:
            if time.monotonic() - self.snap_mono >= self.interval or not self.snap:
                self.snap, self.snap_mono, self.snap_wall = self.telemetry.data(), time.monotonic(), time.time()
            status, message, data, updated, valid = "online", "", self.snap, self.snap_wall, self.interval
        elif has_poll and self.state in ("sleeping", "connecting", "handshake", "streaming"):
            status, message = "online", ""
            data, updated, valid = self.telemetry.data(), self.polled_wall, self.interval
        else:
            # the newest thing we know: last telemetry or the last advertisement;
            # the widget shows it dimmed with its age when it is not fresh any more
            if has_poll and self.polled_wall >= self.seen_wall:
                data, updated = self.telemetry.data(), self.polled_wall
            else:
                # the last direction holds until the % moves the other way: on battery
                # with a small load 1 % can take hours
                data = {"soc": advert_soc(self.adv), "soc_source": "advert", "trend": self.trend}
                anchor = self.estimator.anchor()
                if anchor is not None:
                    # the widget turns these into minutes, down to its own reserve level
                    data.update(anchor)
                updated = self.seen_wall
            valid = self.passive_interval
            status, message = "passive", ""
            if time.monotonic() - self.seen_mono > LOST_AFTER:
                status, message = "not_found", "Not heard for a while"
            elif self.auth_rejected:
                status, message = "auth_error", self.message
            elif not self.user_id:
                message = "Battery level only: run `ecoflow-river login` for details"
            elif self.state in ("connecting", "handshake"):
                status, message = "connecting", f"Connecting: {self.step}"
            elif self.state == "backoff":
                status, message = "disconnected", self.message

        return {
            "serial": self.serial,
            "model": self.telemetry.model,
            "name": self.adv.name,
            "address": self.adv.address,
            "status": status,
            "message": message,
            "updated": int(updated),
            "valid_for": valid,   # seconds until the next scheduled update
            "data": data,
        }


class Manager:
    def __init__(self, cfg: Dict[str, Any]) -> None:
        self.user_id = str(cfg.get("user_id") or "")
        self.cfg: Dict[str, Any] = cfg
        self.cfg_stamp = config_stamp()
        self.only: List[str] = [str(s) for s in cfg.get("only", [])]
        self.bz = Bluez()
        self.scanner = Scanner(self.bz, self.on_advert)
        self.stations: Dict[str, Station] = {}
        self.error = ""
        self.scan_started = 0.0
        self.last_discovery = -DISCOVERY_EVERY
        self.last_payload = ""
        self.last_write = 0.0
        self.bt = self.bz.adapter_state()
        self.bt_checked = time.monotonic()
        self.bz.on_adapter_change(self.check_bluetooth)

    def check_bluetooth(self) -> None:
        state = self.bz.adapter_state()
        self.bt_checked = time.monotonic()
        if state == self.bt:
            return
        log.warning("Bluetooth adapter: %s", state)
        self.bt = state
        if state != "on":
            self.scanner.stop()
            for st in self.stations.values():
                if st.link is not None:
                    st._fail(f"Bluetooth is {state}")

    def on_advert(self, adv: Advert) -> None:
        if adv.serial[:4] not in MODELS:
            return
        if self.only and adv.serial not in self.only:
            return
        st = self.stations.get(adv.serial)
        if st is None:
            log.info("found %s %s at %s", MODELS[adv.serial[:4]], adv.serial, adv.address)
            st = self.stations[adv.serial] = Station(self.bz, adv, self.user_id,
                                                     self.interval_for(adv.serial))
        st.heard(adv)

    def interval_for(self, serial: str) -> int:
        """Per-station interval (set by that station's widget), else the global one."""
        value = self.cfg.get("intervals", {}).get(serial, self.cfg.get("interval", DEFAULT_INTERVAL))
        try:
            return min(MAX_INTERVAL, max(MIN_INTERVAL, int(value)))
        except (TypeError, ValueError):
            return DEFAULT_INTERVAL

    def reload_config(self) -> None:
        """Widgets change the interval through the CLI; pick it up without a restart."""
        stamp = config_stamp()
        if stamp == self.cfg_stamp:
            return
        self.cfg_stamp = stamp
        self.cfg = load_config()
        for st in self.stations.values():
            st.set_interval(self.interval_for(st.serial))

    def tick(self) -> None:
        self.reload_config()
        if self.bt != "on":
            if time.monotonic() - self.bt_checked >= BT_RECHECK:
                self.check_bluetooth()
            if self.bt != "on":
                return
        stations = list(self.stations.values())
        for st in stations:
            st.watchdog()
        self._scan_control(stations)
        if self.scanner.active:
            return
        for st in stations:
            if st.connects and st.due() and st.advert_fresh():
                st.connect()
                break   # one connection attempt at a time keeps the radio calm

    def _scan_control(self, stations: List[Station]) -> None:
        now = time.monotonic()
        wanted = [st for st in stations if st.needs_advert()]
        if self.scanner.active:
            # stop as soon as every station we scanned for was heard, or on the cap
            if (stations and not wanted) or now - self.scan_started >= SCAN_MAX:
                self.scanner.stop()
                log.debug("scan stopped after %.1fs", now - self.scan_started)
            return
        if any(st.state in ("connecting", "handshake") for st in stations):
            return
        period = DISCOVERY_EVERY if stations else 60
        discover = now - self.last_discovery >= period
        if not (wanted or discover):
            return
        try:
            self.scanner.start()
            self.error = ""
        except BleError as e:
            self.error = f"Bluetooth: {e}"
            log.warning("scan failed: %s", e)
            self.check_bluetooth()
            return
        self.scan_started = now
        log.debug("scan started (%s)", "discovery" if discover else "refresh")
        if discover:
            self.last_discovery = now

    def write(self, force: bool = False) -> None:
        body = {
            "version": __version__,
            "account_linked": bool(self.user_id),
            "bluetooth": self.bt,
            "error": self.error,
            "devices": [st.entry() for _, st in sorted(self.stations.items())],
        }
        payload = json.dumps(body, sort_keys=True)
        now = time.monotonic()
        if not force and payload == self.last_payload and now - self.last_write < HEARTBEAT_WRITE:
            return
        self.last_payload, self.last_write = payload, now
        log.debug("devices.json written")
        write_json_atomic(DEVICES_FILE, dict(body, updated=int(time.time())))

    def run(self) -> None:
        mode = "battery level only (no account linked)"
        if self.user_id:
            mode = f"telemetry every {self.interval_for('')}s by default"
        log.info("ecoflow-river %s started: %s", __version__, mode)
        self.write(force=True)
        every(TICK, self.tick)
        every(TICK, self.write)
        self.tick()
        try:
            run_loop()
        finally:
            for st in self.stations.values():
                st.shutdown()
            self.scanner.stop()
            try:
                DEVICES_FILE.unlink()   # the widget then says "service is not running"
            except FileNotFoundError:
                pass
            log.info("stopped")


def run(cfg: Dict[str, Any]) -> None:
    Manager(cfg).run()
