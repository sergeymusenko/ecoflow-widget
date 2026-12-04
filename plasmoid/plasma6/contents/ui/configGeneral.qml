import QtQuick
import org.kde.kcmutils as KCM
import org.kde.plasma.plasma5support as P5Support

KCM.SimpleKCM {
    property alias cfg_device: form.device
    property alias cfg_updateInterval: form.updateInterval
    property alias cfg_batteryMode: form.batteryMode
    property alias cfg_batteryStyle: form.batteryStyle
    property alias cfg_notifyLow: form.notifyLow
    property alias cfg_reserveLevel: form.reserveLevel
    property alias cfg_showModel: form.showModel
    property alias cfg_showPercent: form.showPercent
    property alias cfg_fontSize: form.fontSize
    property alias cfg_fontBold: form.fontBold
    property alias cfg_lowLevel: form.lowLevel
    property alias cfg_staleSeconds: form.staleSeconds

    ConfigForm {
        id: form
    }

    property var reader: P5Support.DataSource {
        engine: "executable"
        interval: 3000
        connectedSources: ['cat "$XDG_RUNTIME_DIR/ecoflow-river/devices.json" 2>/dev/null']
        onNewData: (sourceName, data) => form.devicesJson = data.stdout
    }
}
