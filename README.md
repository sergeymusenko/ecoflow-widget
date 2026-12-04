# EcoFlow River widget for KDE Plasma

A panel widget for **KDE Plasma 5 and 6** that shows the battery of an
**EcoFlow River 2 / River 2 Pro / River 2 Max** power station. It talks to the station
directly over **Bluetooth LE**, with no cloud and no Wi-Fi involved.

* **Panel:** a battery glyph (left of the text, behind it, or hidden; colour or
  monochrome), the model name and a large percentage. The percentage is in the text
  colour while charging, green on battery and red below the warning level.
* **Hover:** a card in the style of the EcoFlow app: percentage, time until empty or
  full, battery temperature.
* **Time left** is labelled "until fully charged" or "until discharged".
* **Click:** the same card plus details: AC, solar and car input, AC, USB-C, USB-A and
  12 V output, charge limits, battery health and cycles.
* Follows the light or dark Plasma theme.
* **Several stations:** add the widget once per station and choose the station in its
  settings.
* **Update rate per widget:** from 5 seconds (live) to 10 minutes, 1 minute by default.
* **Light on the battery it watches:** see [Power use](#power-use).
* **Low battery notification** at a level you choose.
* **Survives lost links:** when Bluetooth is off or the station is out of range, the
  widget turns black-and-white, says why and keeps the last known values with their
  age.

> Unofficial project, not affiliated with EcoFlow.

## Requirements

Nothing beyond what a stock KDE desktop already has:

* KDE Plasma 5.24+ or 6.x
* Bluetooth adapter with BLE (BlueZ)
* `python3` with `python3-dbus` and `python3-gi`. These are preinstalled on Kubuntu,
  KDE neon and Fedora KDE. The installer tells you the package names if they are
  missing.

No pip, no virtualenv, no compiled code and no downloads at install time. The BLE
protocol and its crypto (AES and ECDH) are implemented in plain Python, readable in
[`daemon/ecoflow_river/`](daemon/ecoflow_river/).

## Install

```sh
git clone https://github.com/sergeymusenko/ecoflow-widget.git
cd ecoflow-widget
./install.sh
```

Then right-click the panel, choose **Add Widgets…** and pick **EcoFlow River Monitor**.
On Plasma 5, if the widget is not in the list yet, log out and back in.

The installer prints every command it runs. It needs no root and only writes into
your home directory:

| What | Where |
|---|---|
| service code | `~/.local/share/ecoflow-river/` |
| `ecoflow-river` command | `~/.local/bin/ecoflow-river` (symlink) |
| systemd **user** unit | `~/.config/systemd/user/ecoflow-river.service` |
| widget | `~/.local/share/plasma/plasmoids/ecoflow.river.monitor/` |
| live state (tmpfs) | `$XDG_RUNTIME_DIR/ecoflow-river/devices.json` |
| your settings | `~/.config/ecoflow-river/config.json` (only after `login`) |

To upgrade, `git pull` and run `./install.sh` again. Your widget settings are kept.
On Plasma 5, reload the panel afterwards to pick up the new widget code:
`plasmashell --replace & disown` (or log out and back in).

## Two modes

### Minimal: battery level only, no account

The station broadcasts its battery percentage in its Bluetooth advertisement. Right
after installation the widget shows this number. It is read-only and never connects
to the station.

Charging or not is inferred from the percentage: falling means on battery, rising means
charging, and until the first change it is assumed to be charging. The station only
updates its broadcast when the percentage changes, so the indicator follows a few
minutes after plugging in or unplugging.

Time left is estimated too, from how fast the percentage changes: the service records
the moment of each 1 % step and divides the steps by the time they took over the last
hour. On battery the time is counted down to the station's lower charge limit, which
the widget cannot read in this mode: set it in **Discharge stops at, %** (default 5).
While charging it is the time to 100 %. The first estimate appears after two steps in
one direction (a few minutes under a typical load) and is marked "≈" in the card. If the next step is late because the
load dropped, the estimate grows right away. Suspend, gaps in reception and plugging in
or unplugging start the history over.

While the widget runs in this mode, its settings show a hint with the command to link
the account. The hint disappears once full telemetry works.

### Full telemetry: link your EcoFlow account once

Power in and out, time left, ports and temperature are only available over an
authenticated BLE connection. The station accepts it only from the account it is bound
to in the EcoFlow app, identified by a numeric **user ID**.

```sh
ecoflow-river login        # same e-mail and password as in the EcoFlow app
systemctl --user restart ecoflow-river
```

`login` sends **one** HTTPS request to `api.ecoflow.com`, the same server the EcoFlow
mobile app signs in to. It stores only the returned user ID in
`~/.config/ecoflow-river/config.json` with mode 600. The password is not stored. After
that everything is local Bluetooth. The code is about 20 lines in
[`cli.py`](daemon/ecoflow_river/cli.py).

* If you already know your user ID: `ecoflow-river set-user-id 1234567890`.
* If your account is on the EU servers: `ecoflow-river login --server eu`.

You can switch back to minimal mode at any time: delete `config.json` and restart the
service.

### Several stations nearby

The service tracks every River 2 it hears and writes them all to `devices.json`. Each
widget instance shows the station chosen in its settings (**Station:**), or the first
one found.

Stations bound to another account, such as a neighbour's, reject the login once. After
that they are only shown in minimal mode and are not retried. To ignore everything
except your own stations:

```sh
ecoflow-river only R621XXXXXXXXXXXX R601YYYYYYYYYYYY   # no arguments = track all again
systemctl --user restart ecoflow-river
```

## Widget settings

Right-click the widget and choose **Configure…**:

| Setting | What it does |
|---|---|
| Station | Which station this widget shows, or the first one found |
| Update every | 5 s to 10 min, default 1 min (see [Update rate](#update-rate)) |
| Battery icon | Left of the text (default), behind the text, or hidden |
| Battery style | Colour, or monochrome for black-and-white icon themes |
| Show model name / Show battery percentage | Panel text. With both off, only the battery icon is shown |
| Font size, pt / Bold | Font of the percentage when it is the only text on the panel (default: system font size, regular), so it lines up with other text widgets |
| Low battery warning, % / Show a notification | The percentage turns red below this level; optional desktop notification once it is reached, again only after the station has charged above it |
| Discharge stops at, % | Minimal mode only: the station's lower charge limit (default 5). The time left on battery is counted down to it. In full mode the station reports the time itself, using its own limits |
| Connection lost after, s | How long to wait past a missed update before the widget turns grey |

## Update rate

Pick it in the widget settings (**Update every:**). The widget passes it to the service,
which applies it within seconds. When a station is chosen, the rate applies to that
station only.

* **5 to 15 seconds ("live"):** the Bluetooth link stays open and data is published at
  that rate. This is near real time, but uses more power, and the phone app cannot
  connect over Bluetooth meanwhile.
* **30 seconds to 10 minutes:** the service connects, reads one complete set of
  telemetry (a few seconds) and disconnects. The radio is idle in between and the
  station stays free for the phone.

From the terminal: `ecoflow-river interval 60 [--station SERIAL]`.

## Power use

The computer usually runs from the very station it monitors, so the service is built to
stay out of the way:

* **Brief polls by default:** connect, read, disconnect. There is no permanent BLE link
  unless you pick a live rate.
* **Short scans, only when needed:** a scan starts only when a station is due for an
  update, and it stops as soon as the station is heard, typically after 1 to 2 seconds.
  Minimal mode refreshes no more often than every 30 seconds.
* **Few wake-ups:** the service ticks every 2 seconds and only listens to Bluetooth
  D-Bus signals while it is scanning.
* **Writes only on change:** `devices.json` (on tmpfs, so RAM only) is rewritten only
  when something changes, plus a heartbeat once a minute.
* **The widget reads the file at most every 5 to 30 seconds,** depending on the update
  rate.

## When the link is lost

| Situation | Widget shows |
|---|---|
| Bluetooth switched off / rfkill | "Bluetooth is off" with the last values in grey. It resumes on its own when Bluetooth comes back |
| No adapter / bluetoothd stopped | "No Bluetooth adapter", as above |
| Station out of range or busy with the phone | "Connection lost, retrying", then "Station not found", with the last values in grey |
| Service stopped or crashed | "Service is not running" |

The battery icon and the text turn black-and-white. The last values stay visible for up
to an hour, labelled with their age ("data from 5 min ago").

## Commands

```
ecoflow-river scan             list EcoFlow stations nearby
ecoflow-river login            link the EcoFlow account (once)
ecoflow-river set-user-id ID   same, without logging in
ecoflow-river only [SERIAL..]  track only these stations
ecoflow-river interval N [--station SERIAL]   update every N seconds (5..600)
ecoflow-river run [-v]         run in the foreground (what the service does)
ecoflow-river status           print what the service currently sees
```

Logs: `journalctl --user -u ecoflow-river -f`

## Troubleshooting

* **"Station not found":** the station hides from scans while a phone is connected to
  it over Bluetooth. Close the EcoFlow app, or let the app use Wi-Fi.
* **"Authentication failed":** the user ID is not the account the station is bound to.
  Run `ecoflow-river login` again with the right account or server.
* **"Service is not running":** check `systemctl --user status ecoflow-river`.

## Uninstall

1. Remove the widget from the panel: right-click it and choose **Remove**.
2. Run the uninstaller:

```sh
./uninstall.sh           # keeps ~/.config/ecoflow-river (your user ID)
./uninstall.sh --purge   # removes it too
```

The uninstaller removes everything listed in the install table above: it stops the
service (which also disconnects from the station) and deletes the unit, the program
files, the command symlink, the widget package, the runtime state and, with
`--purge`, the settings. It prints every command it runs.

Two things the system keeps on its own, both harmless:

* Plasma's compiled-QML cache in `~/.cache/plasmashell`, which it rebuilds itself.
* BlueZ's record of devices it has seen, which it keeps for every Bluetooth device
  nearby (`bluetoothctl remove <address>` clears it).

## How it works

```
River 2 ──BLE──▶ ecoflow-river (systemd user service) ──▶ devices.json ──▶ widget(s)
```

The service runs on a single GLib loop and handles any number of stations. The widget is
pure QML and only reads `devices.json`. The shared components in `plasmoid/common/` are
used by both the Plasma 5 and the Plasma 6 package.

## Credits and license

MIT, see [LICENSE](LICENSE).

The protocol knowledge (frame format, session key derivation, the key table,
authentication and packet layouts) is ported from
[rabits/ha-ef-ble](https://github.com/rabits/ha-ef-ble), Apache License 2.0. See
[NOTICE](NOTICE).
