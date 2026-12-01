// Shared state + formatting. Plain QtQuick so it runs on Plasma 5 and 6 alike.
import QtQuick 2.15

QtObject {
    id: m

    // ---- inputs (set by main.qml) -----------------------------------------
    property string device: ""      // serial to show; "" = first station found
    property var st: ({})           // the chosen station's entry from devices.json
    property var devices: []
    property bool fileOk: false
    property real now: Date.now() / 1000
    property int staleSeconds: 30
    property int lowLevel: 20

    // ---- derived ------------------------------------------------------------
    readonly property var d: st.data || ({})
    readonly property int age: st.updated ? Math.max(0, Math.round(now - st.updated)) : -1
    readonly property bool passive: d.soc_source === "advert"
    // advertisement-only updates come every ~30 s, allow for that
    readonly property int staleLimit: staleSeconds + (passive ? 60 : 0)
    readonly property bool fresh: fileOk && age >= 0 && age <= staleLimit
    readonly property bool detailed: fresh && st.status === "connected"

    readonly property bool hasSoc: fresh && typeof d.soc === "number"
    readonly property int soc: hasSoc ? Math.round(d.soc) : -1
    readonly property int inW: detailed ? (d.in_w || 0) : 0
    readonly property int outW: detailed ? (d.out_w || 0) : 0
    readonly property int netW: inW - outW
    readonly property bool charging: detailed && inW > 0 && netW > 0
    readonly property bool low: hasSoc && soc <= lowLevel && !charging
    readonly property int remainMin: {
        if (!detailed)
            return -1
        var v = charging ? d.chg_remain_min : d.dsg_remain_min
        return (typeof v === "number" && v > 0 && v < 5999) ? v : -1
    }
    readonly property string model: st.model || "EcoFlow"

    readonly property string statusText: {
        if (!fileOk)
            return i18n("Service is not running")
        if (!fresh)
            return i18n("No fresh data (%1 s)", age)
        switch (st.status) {
        case "connected":
            if (charging)
                return i18n("Charging, %1", fmtW(inW))
            return outW > 0 ? i18n("Discharging, %1", fmtW(outW)) : i18n("Idle")
        case "passive":      return i18n("Battery level only (no account linked)")
        case "waiting":      return st.message || i18n("Searching for stations…")
        case "searching":    return i18n("Searching for the station…")
        case "connecting":   return i18n("Connecting…")
        case "not_found":    return i18n("Station not found")
        case "auth_error":   return i18n("Authentication failed")
        case "disconnected": return i18n("Connection lost, retrying")
        default:             return st.message || i18n("Error")
        }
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
        devices = all.devices || []
        st = pick(devices) || {
            status: "waiting",
            updated: all.updated,
            message: all.error || (device ? i18n("Station %1 is not in range", device) : "")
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
        for (i = 0; i < list.length; i++)     // prefer one we are connected to
            if (list[i].status === "connected")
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
    function fmtOnOff(v) {
        return v === true ? i18n("on") : (v === false ? i18n("off") : "—")
    }
}
