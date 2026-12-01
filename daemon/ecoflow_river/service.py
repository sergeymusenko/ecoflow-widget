"""The long-running service: tracks every River 2 station in range.

Per station:
  * no account linked     -> battery % from its advertisements (never connects)
  * account linked        -> BLE connection, handshake, full telemetry
  * account rejected      -> falls back to advertisements, never retried this run
                             (it is somebody else's station)

All stations are written to one file, $XDG_RUNTIME_DIR/ecoflow-river/devices.json,
which every widget instance reads and picks its station from.
"""

from __future__ import annotations

import logging
import time
from typing import Any, Dict, List, Optional

from . import __version__
from .ble import Advert, BleError, Bluez, Link, Scanner, cancel, every, later, run_loop
from .config import DEVICES_FILE, write_json_atomic
from .protocol import AUTH_ADDR, AuthError, Session
from .river2 import MODELS, River2

log = logging.getLogger(__name__)

CONNECT_TIMEOUT = 40      # BLE connect + GATT discovery
STEP_TIMEOUT = 15         # each handshake step
RETRY_SEC = 20            # after a dropped/failed connection
SILENCE_LIMIT = 60        # connected but no telemetry -> reconnect
ADVERT_FRESH = 45         # advert must be this recent to try connecting
LOST_AFTER = 120          # not heard for this long -> "not_found"
SCAN_EVERY = 30           # discovery burst period ...
SCAN_FOR = 12             # ... and length
WRITE_EVERY = 2


def advert_soc(adv: Advert) -> Optional[int]:
    """Battery % broadcast in the advertisement (low 7 bits of the status byte)."""
    if adv.status_byte is None:
        return None
    soc = adv.status_byte & 0x7F
    return soc if soc <= 100 else None


class Station:
    def __init__(self, bz: Bluez, adv: Advert, user_id: str) -> None:
        self.bz = bz
        self.user_id = user_id
        self.serial = adv.serial
        self.telemetry = River2(adv.serial)
        self.adv = adv
        self.seen_mono = time.monotonic()
        self.seen_wall = time.time()

        self.state = "idle"          # idle | connecting | handshake | connected | backoff
        self.message = ""
        self.auth_rejected = False
        self.next_try = 0.0
        self.last_data = 0.0
        self.step = ""
        self.link: Optional[Link] = None
        self.session: Optional[Session] = None
        self._timer: Optional[int] = None

    # ----------------------------------------------------------- adverts
    def heard(self, adv: Advert) -> None:
        self.adv = adv
        self.seen_mono = time.monotonic()
        self.seen_wall = time.time()

    @property
    def busy(self) -> bool:
        return self.state in ("connecting", "handshake")

    def want_connect(self) -> bool:
        now = time.monotonic()
        return (bool(self.user_id) and not self.auth_rejected
                and self.state in ("idle", "backoff") and now >= self.next_try
                and now - self.seen_mono < ADVERT_FRESH)

    # -------------------------------------------------------- connection
    def connect(self) -> None:
        log.info("%s: connecting to %s (rssi %s)", self.serial, self.adv.address, self.adv.rssi)
        self.state, self.step, self.message = "connecting", "connect", ""
        self.session = Session(self.serial, self.user_id)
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
        except AuthError as e:
            log.error("%s: authentication rejected: %s", self.serial, e)
            self.auth_rejected = True
            self._fail(f"Authentication rejected: {e}")
        except Exception as e:  # noqa: BLE001 - malformed data must not kill the loop
            self._fail(f"{type(e).__name__}: {e}")

    def _authenticated(self) -> None:
        if self.step == "stream":
            return
        cancel(self._timer)
        self._timer = None
        self.step, self.state = "stream", "connected"
        self.last_data = time.monotonic()
        log.info("%s: authenticated, streaming", self.serial)

    def _fail(self, reason: str) -> None:
        cancel(self._timer)
        self._timer = None
        if self.link is not None:
            link, self.link = self.link, None
            link.close()
        if self.state != "backoff":
            log.warning("%s: %s", self.serial, reason)
        self.state, self.message = "backoff", reason
        self.next_try = time.monotonic() + RETRY_SEC

    def watchdog(self) -> None:
        if self.state == "connected" and time.monotonic() - self.last_data > SILENCE_LIMIT:
            self._fail(f"no telemetry for {SILENCE_LIMIT}s")

    def shutdown(self) -> None:
        if self.link is not None:
            self.link.close(wait=True)
            log.info("%s: disconnected", self.serial)

    # ------------------------------------------------------------ output
    def entry(self) -> Dict[str, Any]:
        now = time.time()
        passive = {"soc": advert_soc(self.adv), "soc_source": "advert"}
        status, message, data, updated = "passive", "", passive, self.seen_wall

        if self.state == "connected":
            status, data, updated = "connected", self.telemetry.data(), now
        elif time.monotonic() - self.seen_mono > LOST_AFTER:
            status, message, data, updated = "not_found", "Not heard for a while", {}, now
        elif self.auth_rejected:
            status, message = "auth_error", self.message
        elif not self.user_id:
            status, message = "passive", "Battery level only: run `ecoflow-river login` for details"
        elif self.busy:
            status, message = "connecting", f"Connecting: {self.step}"
        elif self.state == "backoff":
            status, message = "disconnected", self.message

        return {
            "serial": self.serial,
            "model": self.telemetry.model,
            "name": self.adv.name,
            "address": self.adv.address,
            "rssi": self.adv.rssi,
            "status": status,
            "message": message,
            "updated": int(updated),
            "data": data,
        }


class Manager:
    def __init__(self, cfg: Dict[str, Any]) -> None:
        self.user_id = str(cfg.get("user_id") or "")
        self.only: List[str] = [str(s) for s in cfg.get("only", [])]
        self.bz = Bluez()
        self.scanner = Scanner(self.bz, self.on_advert)
        self.stations: Dict[str, Station] = {}
        self.error = ""

    def on_advert(self, adv: Advert) -> None:
        if adv.serial[:4] not in MODELS:
            return
        if self.only and adv.serial not in self.only:
            return
        st = self.stations.get(adv.serial)
        if st is None:
            log.info("found %s %s at %s", MODELS[adv.serial[:4]], adv.serial, adv.address)
            st = self.stations[adv.serial] = Station(self.bz, adv, self.user_id)
        st.heard(adv)

    def tick(self) -> None:
        for st in self.stations.values():
            st.watchdog()
            if st.want_connect():
                self.scanner.stop()   # some adapters refuse to connect while scanning
                st.connect()

    def scan_cycle(self) -> None:
        stations = list(self.stations.values())
        if any(st.busy for st in stations):
            return
        if stations and all(st.state == "connected" for st in stations):
            return
        try:
            self.scanner.start()
            self.error = ""
        except BleError as e:
            self.error = f"Bluetooth: {e}"
            log.warning("scan failed: %s", e)
            return
        later(SCAN_FOR, self.scanner.stop)

    def write(self) -> None:
        write_json_atomic(DEVICES_FILE, {
            "updated": int(time.time()),
            "version": __version__,
            "account_linked": bool(self.user_id),
            "error": self.error,
            "devices": [st.entry() for _, st in sorted(self.stations.items())],
        })

    def run(self) -> None:
        mode = "full telemetry" if self.user_id else "battery level only (no account linked)"
        log.info("ecoflow-river %s started: %s", __version__, mode)
        self.write()
        self.scan_cycle()
        every(1, self.tick)
        every(SCAN_EVERY, self.scan_cycle)
        every(WRITE_EVERY, self.write)
        try:
            run_loop()
        finally:
            for st in self.stations.values():
                st.shutdown()
            self.scanner.stop()
            log.info("stopped")


def run(cfg: Dict[str, Any]) -> None:
    Manager(cfg).run()
