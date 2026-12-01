"""ecoflow-river {login,set-user-id,scan,run,status}"""

from __future__ import annotations

import argparse
import base64
import getpass
import json
import logging
import sys
import urllib.error
import urllib.request

from .config import CONFIG_FILE, DEVICES_FILE, load_config, save_config

SERVERS = {
    "global": "api.ecoflow.com",
    "eu": "api-e.ecoflow.com",
    "us": "api-a.ecoflow.com",
}


def fetch_user_id(email: str, password: str, host: str) -> str:
    """Sign in exactly like the EcoFlow mobile app does and return the account id."""
    body = json.dumps({
        "email": email,
        "password": base64.b64encode(password.encode()).decode(),
        "scene": "IOT_APP",
        "userType": "ECOFLOW",
        "appVersion": "1.0.0",
        "oauth": {"bundleId": "com.ef.EcoFlow"},
    }).encode()
    req = urllib.request.Request(
        f"https://{host}/auth/login", data=body,
        headers={"Content-Type": "application/json", "Accept": "application/json"})
    with urllib.request.urlopen(req, timeout=20) as resp:
        answer = json.load(resp)
    if str(answer.get("code")) != "0":
        raise RuntimeError(answer.get("message") or "login failed")
    return str(answer["data"]["user"]["userId"])


def _store_user_id(user_id: str) -> None:
    cfg = load_config()
    cfg["user_id"] = user_id
    save_config(cfg)
    print(f"user_id saved to {CONFIG_FILE}")


def cmd_login(args: argparse.Namespace) -> int:
    email = args.email or input("EcoFlow account e-mail: ").strip()
    password = getpass.getpass("Password (sent once to EcoFlow, never stored): ")
    try:
        user_id = fetch_user_id(email, password, SERVERS[args.server])
    except (urllib.error.URLError, RuntimeError, KeyError) as e:
        print(f"Login failed: {e}", file=sys.stderr)
        return 1
    _store_user_id(user_id)
    return 0


def cmd_set_user_id(args: argparse.Namespace) -> int:
    if not args.user_id.isdigit():
        print("user_id is a number", file=sys.stderr)
        return 1
    _store_user_id(args.user_id)
    return 0


def cmd_scan(args: argparse.Namespace) -> int:
    from gi.repository import GLib

    from .ble import Bluez, BleError, Scanner
    from .river2 import MODELS

    found = {}
    loop = GLib.MainLoop()
    scanner = Scanner(Bluez(), lambda adv: found.__setitem__(adv.serial, adv))
    print(f"Listening for EcoFlow stations for {args.seconds:g}s ...")
    try:
        scanner.start()
    except BleError as e:
        print(f"Bluetooth error: {e}", file=sys.stderr)
        return 1
    GLib.timeout_add(int(args.seconds * 1000), loop.quit)
    loop.run()
    scanner.stop()

    if not found:
        print("Nothing heard. Is Bluetooth on and the station awake?")
        return 1
    for a in sorted(found.values(), key=lambda a: -(a.rssi or -999)):
        model = MODELS.get(a.serial[:4], "not supported yet")
        print(f"{a.serial}  {a.address}  {a.name or '-':<12} rssi={a.rssi}  {model}")
    return 0


def cmd_only(args: argparse.Namespace) -> int:
    cfg = load_config()
    cfg["only"] = list(args.serials)
    if not args.serials:
        cfg.pop("only", None)
    save_config(cfg)
    print("Tracking: " + (", ".join(args.serials) if args.serials else "every River 2 in range"))
    return 0


def cmd_interval(args: argparse.Namespace) -> int:
    if not 5 <= args.seconds <= 600:
        print("interval must be 5..600 seconds", file=sys.stderr)
        return 1
    cfg = load_config()
    new = dict(cfg)
    if args.station:
        new["intervals"] = dict(cfg.get("intervals", {}), **{args.station: args.seconds})
    else:
        new["interval"] = args.seconds
    if new != cfg:          # unchanged config keeps its mtime: the service is not poked
        save_config(new)
    where = args.station or "all stations"
    print(f"Update interval for {where}: {args.seconds}s (the service applies it within seconds)")
    return 0


def cmd_run(args: argparse.Namespace) -> int:
    from .service import run

    run(load_config())
    return 0


def cmd_status(args: argparse.Namespace) -> int:
    try:
        print(json.dumps(json.loads(DEVICES_FILE.read_text()), ensure_ascii=False, indent=2))
    except FileNotFoundError:
        print(f"{DEVICES_FILE} not found: is the service running?", file=sys.stderr)
        return 1
    return 0


def main() -> None:
    p = argparse.ArgumentParser(prog="ecoflow-river",
                                description="EcoFlow River 2 BLE monitor for KDE Plasma")
    p.add_argument("-v", "--verbose", action="store_true")
    sub = p.add_subparsers(dest="cmd")
    sub.required = True

    s = sub.add_parser("login", help="get user_id with your EcoFlow app account (once)")
    s.add_argument("--email")
    s.add_argument("--server", choices=sorted(SERVERS), default="global")
    s.set_defaults(func=cmd_login)

    s = sub.add_parser("set-user-id", help="store a known user_id without logging in")
    s.add_argument("user_id")
    s.set_defaults(func=cmd_set_user_id)

    s = sub.add_parser("scan", help="list EcoFlow stations nearby")
    s.add_argument("--seconds", type=float, default=10)
    s.set_defaults(func=cmd_scan)

    s = sub.add_parser("only", help="track only these serials (no arguments = all in range)")
    s.add_argument("serials", nargs="*")
    s.set_defaults(func=cmd_only)

    s = sub.add_parser("interval", help="seconds between updates, 5..600 (default 60)")
    s.add_argument("seconds", type=int)
    s.add_argument("--station", help="only for this serial number")
    s.set_defaults(func=cmd_interval)

    s = sub.add_parser("run", help="run the monitor (what the systemd service does)")
    s.set_defaults(func=cmd_run)

    s = sub.add_parser("status", help="print what the service currently sees")
    s.set_defaults(func=cmd_status)

    args = p.parse_args()

    level = logging.INFO
    if args.verbose:
        level = logging.DEBUG
    logging.basicConfig(level=level, format="%(levelname)s %(name)s: %(message)s")

    try:
        sys.exit(args.func(args))
    except KeyboardInterrupt:
        sys.exit(130)
