#!/bin/sh
# Removes everything install.sh created. Every command is printed before it runs.
#
#   ./uninstall.sh           keep ~/.config/ecoflow-river (your user_id)
#   ./uninstall.sh --purge   remove that too: nothing is left behind
set -u

# ---- settings -------------------------------------------------------------
APP_DIR="$HOME/.local/share/ecoflow-river"
UNIT="$HOME/.config/systemd/user/ecoflow-river.service"
CONF_DIR="$HOME/.config/ecoflow-river"
RUN_DIR="/run/user/$(id -u)/ecoflow-river"
APPLETS_RC="$HOME/.config/plasma-org.kde.plasma.desktop-appletsrc"
WIDGET_ID="ecoflow.river.monitor"
PURGE=0

if [ -n "${XDG_RUNTIME_DIR:-}" ]; then
    RUN_DIR="$XDG_RUNTIME_DIR/ecoflow-river"
fi
if [ "${1:-}" = "--purge" ]; then
    PURGE=1
fi

run() { printf '  + %s\n' "$*"; "$@"; }

# Widgets still placed on a panel would turn into "unknown widget" placeholders.
if [ -f "$APPLETS_RC" ] && grep -q "plugin=$WIDGET_ID" "$APPLETS_RC"; then
    echo "The widget is still on a panel or the desktop."
    echo "Remove it first (right-click it -> Remove), then run this script again."
    printf 'Continue anyway? [y/N] '
    read -r answer
    case "$answer" in
        y|Y) ;;
        *) exit 1 ;;
    esac
fi

# service (stopping it also disconnects from the station)
run systemctl --user disable --now ecoflow-river.service
run rm -f "$UNIT"
run systemctl --user daemon-reload
run systemctl --user reset-failed ecoflow-river.service 2>/dev/null

# program files and runtime state
run rm -f "$HOME/.local/bin/ecoflow-river"
run rm -rf "$APP_DIR" "$RUN_DIR"

# widget package
for kpt in kpackagetool6 kpackagetool5; do
    if command -v "$kpt" >/dev/null 2>&1 && "$kpt" -t Plasma/Applet -s "$WIDGET_ID" >/dev/null 2>&1; then
        run "$kpt" -t Plasma/Applet -r "$WIDGET_ID"
    fi
done

if [ "$PURGE" -eq 1 ]; then
    run rm -rf "$CONF_DIR"
else
    echo "Kept $CONF_DIR (your user_id). Use --purge to remove it."
fi
echo "Removed."
