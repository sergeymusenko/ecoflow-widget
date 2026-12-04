#!/bin/sh
# Installs ecoflow-river into your home directory. No root, no downloads:
# everything comes from this checkout. Every command is printed before it runs.
#
#   ./install.sh            install / upgrade (Plasma version is auto-detected)
#   ./install.sh --plasma 5 force the Plasma 5 widget
set -eu

# ---- settings -------------------------------------------------------------
SRC=$(cd "$(dirname "$0")" && pwd)
PYTHON="/usr/bin/python3"
APP_DIR="$HOME/.local/share/ecoflow-river"
BIN_DIR="$HOME/.local/bin"
UNIT_DIR="$HOME/.config/systemd/user"
WIDGET_ID="ecoflow.river.monitor"
PLASMA=""

if [ "${1:-}" = "--plasma" ] && [ -n "${2:-}" ]; then
    PLASMA="$2"
fi
if [ -z "$PLASMA" ] && command -v kpackagetool6 >/dev/null 2>&1; then
    PLASMA=6
fi
if [ -z "$PLASMA" ] && command -v kpackagetool5 >/dev/null 2>&1; then
    PLASMA=5
fi

run() { printf '  + %s\n' "$*"; "$@"; }
step() { printf '\n\033[1m==> %s\033[0m\n' "$*"; }
die() { printf '\033[31merror:\033[0m %s\n' "$*" >&2; exit 1; }

# ---- 1. check what the system already has --------------------------------
step "Checking requirements"
[ -n "$PLASMA" ] || die "KDE Plasma not found (no kpackagetool5/kpackagetool6)"
echo "  Plasma $PLASMA"
"$PYTHON" -c 'import dbus, gi; from gi.repository import GLib' 2>/dev/null || die "$PYTHON needs D-Bus and GLib bindings:
    Debian/Ubuntu/Kubuntu:  sudo apt install python3-dbus python3-gi
    Fedora:                 sudo dnf install python3-dbus python3-gobject
    Arch/Manjaro:           sudo pacman -S python-dbus python-gobject
    openSUSE:               sudo zypper install python3-dbus-python python3-gobject"
echo "  $("$PYTHON" --version), python3-dbus, python3-gi: ok"

# ---- 2. service ------------------------------------------------------------
step "Installing the service to $APP_DIR"
run mkdir -p "$APP_DIR" "$BIN_DIR" "$UNIT_DIR"
run rm -rf "$APP_DIR/ecoflow_river"
run cp -r "$SRC/daemon/ecoflow_river" "$APP_DIR/"
run cp "$SRC/daemon/ecoflow-river" "$APP_DIR/"
run ln -sf "$APP_DIR/ecoflow-river" "$BIN_DIR/ecoflow-river"
run cp "$SRC/systemd/ecoflow-river.service" "$UNIT_DIR/"
run systemctl --user daemon-reload
run systemctl --user enable ecoflow-river.service
run systemctl --user restart ecoflow-river.service

# ---- 3. widget ---------------------------------------------------------------
step "Installing the Plasma $PLASMA widget"
BUILD=$(mktemp -d)
trap 'rm -rf "$BUILD"' EXIT
PKG="$BUILD/$WIDGET_ID"
cp -r "$SRC/plasmoid/plasma$PLASMA" "$PKG"
cp -r "$SRC/plasmoid/common/config" "$PKG/contents/"
cp "$SRC/plasmoid/common/ui/"*.qml "$SRC/plasmoid/common/ui/"*.js "$PKG/contents/ui/"
if [ "$PLASMA" = 6 ]; then
    # shared files are written with Qt5 versioned imports; Qt6 wants them bare
    sed -E -i 's/^(import [A-Za-z0-9_.]+) [0-9]+(\.[0-9]+)?/\1/' \
        "$PKG/contents/config/config.qml" "$PKG"/contents/ui/*.qml
fi
for po in "$SRC"/plasmoid/translate/*.po; do
    lang=$(basename "$po" .po)
    mkdir -p "$PKG/contents/locale/$lang/LC_MESSAGES"
    "$PYTHON" "$SRC/tools/po2mo.py" "$po" "$PKG/contents/locale/$lang/LC_MESSAGES/plasma_applet_$WIDGET_ID.mo"
done

KPT="kpackagetool$PLASMA"
if "$KPT" -t Plasma/Applet -s "$WIDGET_ID" >/dev/null 2>&1; then
    run "$KPT" -t Plasma/Applet -u "$PKG"
else
    run "$KPT" -t Plasma/Applet -i "$PKG"
fi

# ---- next steps ----------------------------------------------------------------
cat <<EOF

Done. The service is running and already shows the battery level.

  * Add the widget: right-click the panel -> Add Widgets -> "EcoFlow River Monitor"
    (after an upgrade: log out/in or run: plasmashell --replace & disown)
  * For power, time left and ports, link your EcoFlow app account once:
        ecoflow-river login
        systemctl --user restart ecoflow-river
  * Logs: journalctl --user -u ecoflow-river -f
EOF
