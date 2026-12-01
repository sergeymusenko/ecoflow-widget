"""Decoding of River 2 / River 2 Pro / River 2 Max heartbeat packets.

Binary layouts follow rabits/ha-ef-ble `eflib/model` (Apache License 2.0, see NOTICE).
Only the fields the widget uses are kept; everything after the last needed field is
ignored, and short (older firmware) payloads are decoded as far as they go.
"""

import struct
from typing import Any, Dict, List, Optional, Tuple

from .protocol import Packet

MODELS = {
    "R601": "River 2", "R603": "River 2",
    "R621": "River 2 Pro", "R623": "River 2 Pro",
    "R611": "River 2 Max", "R613": "River 2 Max",
}

Layout = List[Tuple[str, str]]  # (field name or "", struct format)

PD: Layout = [  # DirectPdHeartbeatPack, src 0x02
    ("", "B"), ("", "4s"), ("", "4s"), ("", "4s"), ("", "B"),
    ("soc_pd", "B"), ("watts_out_sum", "H"), ("watts_in_sum", "H"), ("remain_time", "i"),
    ("", "B"), ("dc_out_state", "B"),
    ("usb1_watts", "B"), ("usb2_watts", "B"), ("qc_usb1_watts", "B"), ("qc_usb2_watts", "B"),
    ("typec1_watts", "B"), ("typec2_watts", "B"), ("", "B"), ("", "B"),
    ("car_state", "B"), ("car_watts", "B"),
]

EMS: Layout = [  # DirectEmsDeltaHeartbeatPack, src 0x03 cmd 0x02
    ("chg_state", "B"), ("", "B"), ("", "B"), ("", "I"), ("", "I"), ("", "B"),
    ("max_charge_soc", "B"), ("", "B"), ("", "B"), ("", "B"), ("", "B"),
    ("chg_remain_time", "I"), ("dsg_remain_time", "I"), ("", "B"),
    ("f32_lcd_show_soc", "f"), ("", "3s"), ("", "B"), ("", "B"), ("", "I"), ("", "I"),
    ("min_dsg_soc", "B"),
]

BMS: Layout = [  # DirectBmsMDeltaHeartbeatPack, src 0x03 cmd 0x32
    ("", "B"), ("", "B"), ("", "B"), ("", "I"), ("", "I"),
    ("soc_bms", "B"), ("vol", "I"), ("amp", "i"), ("temp", "B"), ("", "B"),
    ("design_cap", "I"), ("remain_cap", "I"), ("full_cap", "I"), ("cycles", "I"),
    ("soh", "B"), ("", "H"), ("", "H"), ("", "B"), ("", "B"), ("", "B"), ("", "B"),
    ("", "B"), ("", "B"), ("", "I"), ("f32_show_soc", "f"),
]

INV: Layout = [  # DirectInvDeltaHeartbeatPack, src 0x04
    ("", "I"), ("", "I"), ("", "B"), ("ac_in_watts", "H"), ("ac_out_watts", "H"),
]

MPPT: Layout = [  # Mr330MpptHeart, src 0x05
    ("", "I"), ("", "4s"), ("", "I"), ("", "I"), ("mppt_in_watts", "H"),
    ("", "I"), ("", "I"), ("", "H"), ("", "h"),
    ("", "B"), ("cfg_chg_type", "B"), ("", "B"), ("", "B"),
    ("", "I"), ("", "I"), ("", "H"), ("", "I"), ("", "I"), ("", "H"), ("", "h"),
    ("car_on", "B"), ("", "h"), ("", "B"), ("", "B"), ("", "I"),
    ("", "B"), ("cfg_ac_enabled", "B"), ("cfg_ac_xboost", "B"),
]


def unpack(layout: Layout, data: bytes) -> Dict[str, Any]:
    """Decode as many leading fields as `data` holds."""
    out: Dict[str, Any] = {}
    offset = 0
    for name, fmt in layout:
        size = struct.calcsize("<" + fmt)
        if offset + size > len(data):
            break
        if name:
            out[name] = struct.unpack_from("<" + fmt, data, offset)[0]
        offset += size
    return out


class River2:
    """Accumulates heartbeat fields and renders the `data` object of devices.json."""

    def __init__(self, serial: str) -> None:
        self.serial = serial
        self.model = MODELS.get(serial[:4], "River 2")
        self.raw: Dict[str, Any] = {}
        self.seen: set = set()      # heartbeat kinds received since reset_seen()

    # PD carries power totals, EMS time left, BMS soc/temperature: enough to show
    CORE = {"pd", "ems", "bms"}
    ALL = CORE | {"inv", "mppt"}

    def reset_seen(self) -> None:
        self.seen = set()

    def has_core(self) -> bool:
        return self.CORE <= self.seen

    def has_all(self) -> bool:
        return self.ALL <= self.seen

    def feed(self, p: Packet) -> bool:
        key = (p.src, p.cmd_set, p.cmd_id)
        kind, layout = "", None  # type: str, Optional[Layout]
        if key == (0x02, 0x20, 0x02):
            kind, layout = "pd", PD
        elif key == (0x03, 0x20, 0x02):
            kind, layout = "ems", EMS
        elif key == (0x03, 0x20, 0x32):
            kind, layout = "bms", BMS
        elif p.src == 0x04 and p.cmd_id == 0x02:
            kind, layout = "inv", INV
        elif key == (0x05, 0x20, 0x02):
            kind, layout = "mppt", MPPT
        if layout is None:
            return False
        self.raw.update(unpack(layout, p.payload))
        self.seen.add(kind)
        return True

    def data(self) -> Dict[str, Any]:
        r = self.raw.get
        soc = r("f32_show_soc")
        if soc is None:
            soc = r("f32_lcd_show_soc")
        if soc is None:
            soc = r("soc_pd")

        dc_in = r("mppt_in_watts")
        dc_mode = {0: "auto", 1: "solar", 2: "car"}.get(r("cfg_chg_type"))

        def flag(v):
            return None if v is None else v == 1

        def total(*names):
            vals = [r(n) for n in names if r(n) is not None]
            return sum(vals) if vals else None

        return {
            "soc": None if soc is None else round(float(soc), 1),
            "in_w": r("watts_in_sum"),
            "out_w": r("watts_out_sum"),
            "ac_in_w": r("ac_in_watts"),
            "ac_out_w": r("ac_out_watts"),
            "dc_in_w": dc_in,
            "solar_in_w": dc_in if dc_mode == "solar" else (0 if dc_in is not None else None),
            "car_in_w": dc_in if dc_mode == "car" else (0 if dc_in is not None else None),
            "usbc_out_w": total("typec1_watts", "typec2_watts"),
            "usba_out_w": total("usb1_watts", "usb2_watts", "qc_usb1_watts", "qc_usb2_watts"),
            "dc12v_out_w": r("car_watts"),
            "chg_remain_min": r("chg_remain_time"),
            "dsg_remain_min": r("dsg_remain_time"),
            "temp_c": r("temp"),
            "cycles": r("cycles"),
            "soh": r("soh"),
            "ac_on": flag(r("cfg_ac_enabled")),
            "dc12v_on": flag(r("car_on") if r("car_on") is not None else r("car_state")),
            "xboost_on": flag(r("cfg_ac_xboost")),
            "soc_min": r("min_dsg_soc"),
            "soc_max": r("max_charge_soc"),
            "dc_mode": dc_mode,
        }
