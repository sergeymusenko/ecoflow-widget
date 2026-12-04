// Shared state + formatting. Plain QtQuick so it runs on Plasma 5 and 6 alike.
import QtQuick 2.15
import "remaining.js" as Remaining

QtObject {
    id: m

    // ---- inputs (set by main.qml) -----------------------------------------
    property string device: ""      // serial to show; "" = first station found
    property var st: ({})           // the chosen station's entry from devices.json
    property var devices: []
    property bool fileOk: false
    property real now: Date.now() / 1000
    property int staleSeconds: 30     // grace period after a missed update
    property int lowLevel: 20
    property int reserve: 5           // battery-level-only: discharge stops here, not at 0 %
    property bool notifyLow: true
    property bool monoBattery: false  // draw the battery in the theme text colour only

    // emitted once when the battery drops to lowLevel while not charging
    signal lowBattery(int soc)
    property bool lowNotified: false

    property int fileUpdated: 0       // service heartbeat (top-level "updated")
    property string bluetooth: "on"   // on | off | missing, as seen by the service

    // ---- derived ------------------------------------------------------------
    readonly property var d: st.data || ({})
    readonly property int age: st.updated ? Math.max(0, Math.round(now - st.updated)) : -1
    readonly property bool passive: d.soc_source === "advert"
    // the service rewrites the file at least every 60 s while it runs
    readonly property bool serviceAlive: fileOk && now - fileUpdated < 150
    // the service says when its next update is due (poll interval); allow for that
    readonly property int staleLimit: staleSeconds + (st.valid_for || 0)
    readonly property bool fresh: serviceAlive && bluetooth === "on" && age >= 0 && age <= staleLimit
    // last known values stay visible (dimmed, with their age) for up to an hour
    readonly property bool hasData: fileOk && age >= 0 && age < 3600
    // connection lost (Bluetooth off, out of range, phone connected): last values
    // stay visible, drawn in grey
    readonly property bool lost: hasData && !fresh
    readonly property bool detailed: hasData && typeof d.in_w === "number"

    readonly property bool hasSoc: hasData && typeof d.soc === "number"
    readonly property int soc: hasSoc ? Math.round(d.soc) : -1
    readonly property int inW: detailed ? (d.in_w || 0) : 0
    readonly property int outW: detailed ? (d.out_w || 0) : 0
    readonly property int netW: inW - outW
    // "charging" and "time left" are only meaningful while the data is current
    // with telemetry: input exceeds output; battery-level-only: the % is rising
    // battery-level-only: the advertised % falling means on battery; rising or not
    // known yet (right after start) counts as charging
    readonly property bool charging: fresh && (detailed ? (inW > 0 && netW > 0) : d.trend !== "down")
    readonly property bool low: hasSoc && soc <= lowLevel && !charging
    // full mode: the station's own figures (it knows its charge limits);
    // battery-level-only: estimated from how fast the advertised % changes, down to
    // `reserve` % on battery or up to 100 % while charging
    readonly property bool remainEstimated: !detailed && d.est_steps > 0
    readonly property int remainMin: {
        if (!fresh)
            return -1
        if (remainEstimated)
            return Remaining.minutesLeft(d, now, reserve)
        if (!detailed)
            return -1
        var v = charging ? d.chg_remain_min : d.dsg_remain_min
        return (typeof v === "number" && v >= 0 && v < 5999) ? v : -1
    }
    // what the time means: in battery-level-only mode the direction of the estimate
    readonly property bool remainToFull: remainEstimated ? d.est_dir === "up" : charging
    readonly property string model: st.model || "EcoFlow"

    readonly property string statusText: {
        var base
        if (!fileOk || !serviceAlive)
            base = i18n("Service is not running")
        else if (bluetooth === "off")
            base = i18n("Bluetooth is off")
        else if (bluetooth === "missing")
            base = i18n("No Bluetooth adapter")
        else {
            switch (st.status) {
            case "online":
                if (!fresh)
                    base = i18n("Waiting for data")
                else if (charging)
                    base = i18n("Charging, %1", fmtW(inW))
                else
                    base = outW > 0 ? i18n("Discharging, %1", fmtW(outW)) : i18n("Idle")
                break
            case "passive":      base = charging ? i18n("Charging") : i18n("On battery"); break
            case "waiting":      base = st.message || i18n("Searching for stations…"); break
            case "connecting":   base = i18n("Connecting…"); break
            case "not_found":    base = i18n("Station not found"); break
            case "auth_error":   base = i18n("Authentication failed"); break
            case "disconnected": base = i18n("Connection lost, retrying"); break
            default:             base = st.message || i18n("Error")
            }
        }
        return lost ? base + " · " + i18n("data from %1 ago", fmtAge(age)) : base
    }

    // theme icon name, used where a plain icon is needed (system tray, widget list)
    readonly property string iconName: {
        if (!hasSoc)
            return "battery-missing"
        var step = Math.min(100, Math.max(0, Math.round(soc / 10) * 10))
        return "battery-" + ("00" + step).slice(-3) + (charging ? "-charging" : "")
    }

    // ---- io ------------------------------------------------------------------
    function command(customPath) {
        var file = '"$XDG_RUNTIME_DIR/ecoflow-river/devices.json"'
        if (customPath && customPath.length > 0)
            file = '"' + customPath.replace(/"/g, '\\"') + '"'
        return "cat " + file + " 2>/dev/null"
    }

    function parse(stdout, exitCode) {
        now = Date.now() / 1000
        if (exitCode !== 0) {
            fileOk = false
            return
        }
        var all
        try {
            all = JSON.parse(stdout)
        } catch (e) {
            fileOk = false
            return
        }
        fileOk = true
        fileUpdated = all.updated || 0
        bluetooth = all.bluetooth || "on"
        devices = all.devices || []
        st = pick(devices) || {
            status: "waiting",
            updated: all.updated,
            message: all.error || (device ? i18n("Station %1 is not in range", device) : "")
        }
        checkLow()
    }

    function checkLow() {
        if (!hasSoc || !fresh)
            return
        if (charging || soc > lowLevel + 2) {
            lowNotified = false       // re-arm once charged a bit
        } else if (notifyLow && soc <= lowLevel && !lowNotified) {
            lowNotified = true
            lowBattery(soc)
        }
    }

    function pick(list) {
        var i
        if (device) {
            for (i = 0; i < list.length; i++)
                if (list[i].serial === device)
                    return list[i]
            return null
        }
        for (i = 0; i < list.length; i++)     // prefer one with full telemetry
            if (list[i].status === "online")
                return list[i]
        return list.length > 0 ? list[0] : null
    }

    // ---- formatting ------------------------------------------------------------
    function fmtW(v) {
        return (typeof v === "number") ? i18n("%1 W", Math.round(v)) : "—"
    }
    function pad2(n) {
        return n < 10 ? "0" + n : "" + n
    }
    function fmtDuration(min) {
        if (min < 0)
            return "—"
        return i18n("%1 h %2 min", Math.floor(min / 60), pad2(min % 60))
    }
    function fmtAge(sec) {
        if (sec < 60)
            return i18n("%1 s", sec)
        if (sec < 3600)
            return i18n("%1 min", Math.round(sec / 60))
        return i18n("%1 h", Math.round(sec / 3600))
    }
    function fmtOnOff(v) {
        return v === true ? i18n("on") : (v === false ? i18n("off") : "—")
    }
}
