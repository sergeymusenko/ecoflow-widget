"""Minimal event-driven BlueZ client over D-Bus (python3-dbus + GLib, both
preinstalled on KDE/GNOME desktops). Everything runs on one GLib main loop, so
any number of stations can be handled at once without threads."""

from __future__ import annotations

import logging
from dataclasses import dataclass, field
from typing import Callable, Dict, List, Optional

import dbus
import dbus.mainloop.glib
from gi.repository import GLib

log = logging.getLogger(__name__)

BLUEZ = "org.bluez"
OBJ_MANAGER = "org.freedesktop.DBus.ObjectManager"
PROPS = "org.freedesktop.DBus.Properties"
ADAPTER = "org.bluez.Adapter1"
DEVICE = "org.bluez.Device1"
CHAR = "org.bluez.GattCharacteristic1"

ECOFLOW_MFR_ID = 0xB5B5

# (notify, write) characteristic pairs used by EcoFlow devices
CHAR_PAIRS = [
    ("00000003-0000-1000-8000-00805f9b34fb", "00000002-0000-1000-8000-00805f9b34fb"),
    ("6e400003-b5a3-f393-e0a9-e50e24dcca9e", "6e400002-b5a3-f393-e0a9-e50e24dcca9e"),
]


class BleError(Exception):
    pass


@dataclass
class Advert:
    path: str
    address: str
    name: str
    rssi: Optional[int]
    serial: str
    mfr: bytes = field(repr=False)

    @property
    def status_byte(self) -> Optional[int]:
        return self.mfr[17] if len(self.mfr) > 17 else None

    @property
    def charging(self) -> Optional[bool]:
        """Bit 0x04 of the flags byte, observed set while charging on a River 2 Pro
        (experimental). The station refreshes it only when its % changes."""
        return bool(self.mfr[22] & 0x04) if len(self.mfr) > 22 else None


def _advert(path: str, props: dict) -> Optional[Advert]:
    mfr = props.get("ManufacturerData", {}).get(dbus.UInt16(ECOFLOW_MFR_ID))
    if mfr is None or len(mfr) < 17:
        return None
    raw = bytes(bytearray(mfr))
    return Advert(
        path=str(path),
        address=str(props.get("Address", "")),
        name=str(props.get("Name", props.get("Alias", ""))),
        rssi=int(props["RSSI"]) if "RSSI" in props else None,
        serial=raw[1:17].rstrip(b"\x00").decode("ascii", "replace"),
        mfr=raw,
    )


def _dbus_error(e: Exception) -> str:
    if isinstance(e, dbus.DBusException):
        return f"{e.get_dbus_name()}: {e.get_dbus_message()}"
    return str(e)


class Bluez:
    def __init__(self) -> None:
        dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
        self.bus = dbus.SystemBus()

    def objects(self) -> dict:
        return self.bus.get_object(BLUEZ, "/").GetManagedObjects(dbus_interface=OBJ_MANAGER)

    def iface(self, path: str, name: str) -> dbus.Interface:
        return dbus.Interface(self.bus.get_object(BLUEZ, path), name)

    def adapter_state(self) -> str:
        """'on', 'off' (adapter present but powered down / rfkill) or 'missing'."""
        try:
            objects = self.objects()
        except dbus.DBusException:
            return "missing"          # bluetoothd is not running
        state = "missing"
        for ifaces in objects.values():
            if ADAPTER in ifaces:
                if ifaces[ADAPTER].get("Powered"):
                    return "on"
                state = "off"
        return state

    def on_adapter_change(self, callback: Callable[[], None]) -> None:
        """Call back when any adapter is powered on/off (a rare, adapter-only signal)."""
        def changed(iface, props, invalidated):
            if "Powered" in props:
                callback()
        self.bus.add_signal_receiver(changed, "PropertiesChanged", PROPS, BLUEZ, arg0=ADAPTER)

    def adapter_path(self) -> str:
        for path, ifaces in self.objects().items():
            if ADAPTER in ifaces and ifaces[ADAPTER].get("Powered"):
                return str(path)
        raise BleError("no powered Bluetooth adapter")


class Scanner:
    """Turns LE discovery on and off and reports EcoFlow advertisements.

    D-Bus signals are only subscribed while scanning, so between scans the
    process is not woken up by other Bluetooth devices nearby.
    """

    def __init__(self, bz: Bluez, on_advert: Callable[[Advert], None]) -> None:
        self.bz = bz
        self.on_advert = on_advert
        self._cache: Dict[str, dict] = {}
        self._adapter: Optional[dbus.Interface] = None
        self._receivers: List = []
        self.active = False

    def _consider(self, path: str) -> None:
        adv = _advert(path, self._cache[path])
        if adv is not None:
            self.on_advert(adv)

    def _on_added(self, path, ifaces):
        if DEVICE in ifaces:
            self._cache[str(path)] = dict(ifaces[DEVICE])
            self._consider(str(path))

    def _on_changed(self, iface, changed, invalidated, path=None):
        if path is None or not ("ManufacturerData" in changed or "RSSI" in changed):
            return
        path = str(path)
        entry = self._cache.setdefault(path, {})
        entry.update(changed)
        if "Address" not in entry:
            try:
                entry.update(self.bz.iface(path, PROPS).GetAll(DEVICE))
            except dbus.DBusException:
                return
        self._consider(path)

    def start(self) -> None:
        if self.active:
            return
        self._cache.clear()   # cached ManufacturerData from earlier scans may be stale
        self._receivers = [
            self.bz.bus.add_signal_receiver(self._on_added, "InterfacesAdded",
                                            OBJ_MANAGER, BLUEZ, "/"),
            self.bz.bus.add_signal_receiver(self._on_changed, "PropertiesChanged", PROPS, BLUEZ,
                                            path_keyword="path", arg0=DEVICE),
        ]
        try:
            self._adapter = self.bz.iface(self.bz.adapter_path(), ADAPTER)
            self._adapter.SetDiscoveryFilter({"Transport": "le", "DuplicateData": dbus.Boolean(True)})
            self._adapter.StartDiscovery()
        except (dbus.DBusException, BleError) as e:
            if not (isinstance(e, dbus.DBusException) and "InProgress" in e.get_dbus_name()):
                self._drop_receivers()
                raise BleError(_dbus_error(e)) from e
        self.active = True

    def _drop_receivers(self) -> None:
        for r in self._receivers:
            r.remove()
        self._receivers = []

    def stop(self) -> None:
        if not self.active:
            return
        self.active = False
        self._drop_receivers()
        try:
            if self._adapter is not None:
                self._adapter.StopDiscovery()
        except dbus.DBusException:
            pass


class Link:
    """One asynchronous GATT connection.

    Callbacks: on_ready() once notifications are on, on_data(bytes) for each
    notification, on_lost(reason) once if anything fails or the link drops.
    """

    def __init__(self, bz: Bluez, device_path: str,
                 on_ready: Callable[[], None],
                 on_data: Callable[[bytes], None],
                 on_lost: Callable[[str], None]) -> None:
        self.bz = bz
        self.path = device_path
        self.on_ready, self.on_data, self.on_lost = on_ready, on_data, on_lost
        self.dev = bz.iface(device_path, DEVICE)
        self._write = None
        self._notify = None
        self._receivers: List = []
        self._closed = False
        self._resolved = False

    # ------------------------------------------------------------------ setup
    def open(self, timeout: float = 30) -> None:
        self._receivers.append(self.bz.bus.add_signal_receiver(
            self._on_dev_changed, "PropertiesChanged", PROPS, BLUEZ, self.path, arg0=DEVICE))
        self.dev.Connect(reply_handler=self._on_connected,
                         error_handler=lambda e: self._lost(f"connect failed: {_dbus_error(e)}"),
                         timeout=timeout)

    def _on_connected(self) -> None:
        try:
            resolved = self.bz.iface(self.path, PROPS).Get(DEVICE, "ServicesResolved")
        except dbus.DBusException as e:
            self._lost(_dbus_error(e))
            return
        if resolved:
            self._setup_gatt()

    def _on_dev_changed(self, iface, changed, invalidated):
        if self._closed:
            return
        if "Connected" in changed and not changed["Connected"]:
            self._lost("disconnected")
        elif changed.get("ServicesResolved"):
            self._setup_gatt()

    def _setup_gatt(self) -> None:
        if self._resolved or self._closed:
            return
        self._resolved = True
        chars = {}
        for path, ifaces in self.bz.objects().items():
            if str(path).startswith(self.path + "/") and CHAR in ifaces:
                chars[str(ifaces[CHAR]["UUID"]).lower()] = str(path)
        for notify_uuid, write_uuid in CHAR_PAIRS:
            if notify_uuid in chars and write_uuid in chars:
                break
        else:
            self._lost("EcoFlow GATT characteristics not found")
            return
        self._notify = self.bz.iface(chars[notify_uuid], CHAR)
        self._write = self.bz.iface(chars[write_uuid], CHAR)
        self._receivers.append(self.bz.bus.add_signal_receiver(
            self._on_value, "PropertiesChanged", PROPS, BLUEZ, chars[notify_uuid], arg0=CHAR))
        self._notify.StartNotify(reply_handler=self.on_ready,
                                 error_handler=lambda e: self._lost(f"notify: {_dbus_error(e)}"))

    def _on_value(self, iface, changed, invalidated):
        if "Value" in changed and not self._closed:
            self.on_data(bytes(bytearray(changed["Value"])))

    # --------------------------------------------------------------- traffic
    def write(self, data: bytes) -> None:
        if self._closed or self._write is None:
            return
        self._write.WriteValue(dbus.Array(data, signature="y"), {"type": "request"},
                               reply_handler=lambda: None,
                               error_handler=lambda e: self._lost(f"write: {_dbus_error(e)}"),
                               timeout=10)

    # --------------------------------------------------------------- teardown
    def _lost(self, reason: str) -> None:
        if self._closed:
            return
        self.close()
        self.on_lost(reason)

    def close(self, wait: bool = False) -> None:
        """Disconnect; wait=True blocks until BlueZ confirms (used on shutdown)."""
        if self._closed:
            return
        self._closed = True
        for r in self._receivers:
            r.remove()
        self._receivers = []
        try:
            if self._notify is not None:
                self._notify.StopNotify(reply_handler=lambda: None, error_handler=lambda e: None)
        except dbus.DBusException:
            pass
        try:
            if wait:
                self.dev.Disconnect(timeout=5)
            else:
                self.dev.Disconnect(reply_handler=lambda: None, error_handler=lambda e: None)
        except dbus.DBusException:
            pass


def run_loop() -> None:
    """Run until SIGTERM/SIGINT, then return so callers can disconnect cleanly."""
    import signal

    loop = GLib.MainLoop()
    for sig in (signal.SIGTERM, signal.SIGINT):
        GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, sig, loop.quit)
    loop.run()


def every(seconds: float, fn: Callable[[], None]) -> None:
    def tick():
        try:
            fn()
        except Exception:  # noqa: BLE001 - a periodic job must never stop the loop
            log.exception("periodic task failed")
        return True
    GLib.timeout_add(int(seconds * 1000), tick)


def later(seconds: float, fn: Callable[[], None]) -> int:
    def once():
        fn()
        return False
    return GLib.timeout_add(int(seconds * 1000), once)


def cancel(source_id: Optional[int]) -> None:
    if source_id:
        GLib.source_remove(source_id)
