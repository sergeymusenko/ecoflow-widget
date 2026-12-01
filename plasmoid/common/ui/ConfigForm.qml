// Settings form; the per-version configGeneral.qml exposes its fields as cfg_*
// and feeds `devicesJson` (the service's devices.json) for the station list.
import QtQuick 2.15
import QtQuick.Controls 2.15 as QQC2
import QtQuick.Layouts 1.15
import org.kde.kirigami 2.15 as Kirigami

Kirigami.FormLayout {
    id: form

    property string device: ""
    property int updateInterval: 60
    property int batteryMode: 0
    property alias notifyLow: notifyLow.checked
    property alias showModel: showModel.checked
    property alias showPercent: showPercent.checked
    property alias lowLevel: lowLevel.value
    property alias staleSeconds: staleSeconds.value
    property string devicesJson: ""

    readonly property var choices: {
        var list = [{ text: i18n("Automatic (first station found)"), value: "" }]
        var seen = {}
        try {
            var devs = JSON.parse(devicesJson).devices || []
            for (var i = 0; i < devs.length; i++) {
                list.push({ text: devs[i].model + "  ·  " + devs[i].serial, value: devs[i].serial })
                seen[devs[i].serial] = true
            }
        } catch (e) {
            // service not running yet: only "Automatic" and the saved choice
        }
        if (device && !seen[device])
            list.push({ text: i18n("%1 (not in range)", device), value: device })
        return list
    }

    QQC2.ComboBox {
        id: deviceBox
        Kirigami.FormData.label: i18n("Station:")
        model: form.choices
        textRole: "text"
        valueRole: "value"
        currentIndex: Math.max(0, indexOfValue(form.device))
        onActivated: form.device = currentValue
    }
    QQC2.Label {
        text: i18n("Each widget can show its own station. Add the widget again for another one.")
        wrapMode: Text.WordWrap
        opacity: 0.7
        Layout.maximumWidth: Kirigami.Units.gridUnit * 22
    }

    QQC2.ComboBox {
        id: intervalBox
        Kirigami.FormData.label: i18n("Update every:")
        textRole: "text"
        valueRole: "value"
        model: [
            { text: i18n("5 seconds (live)"), value: 5 },
            { text: i18n("10 seconds (live)"), value: 10 },
            { text: i18n("15 seconds (live)"), value: 15 },
            { text: i18n("30 seconds"), value: 30 },
            { text: i18n("1 minute"), value: 60 },
            { text: i18n("2 minutes"), value: 120 },
            { text: i18n("5 minutes"), value: 300 },
            { text: i18n("10 minutes"), value: 600 }
        ]
        currentIndex: Math.max(0, indexOfValue(form.updateInterval))
        onActivated: form.updateInterval = currentValue
    }
    QQC2.Label {
        text: i18n("Live keeps the Bluetooth link open: near real time, but uses more power and keeps the phone app from connecting over Bluetooth. Slower rates connect only briefly.")
        wrapMode: Text.WordWrap
        opacity: 0.7
        Layout.maximumWidth: Kirigami.Units.gridUnit * 22
    }

    Item { Kirigami.FormData.isSection: true }

    QQC2.ComboBox {
        id: batteryBox
        Kirigami.FormData.label: i18n("Battery icon:")
        textRole: "text"
        valueRole: "value"
        model: [
            { text: i18n("Left of the text"), value: 0 },
            { text: i18n("Behind the text"), value: 1 },
            { text: i18n("Hidden"), value: 2 }
        ]
        currentIndex: Math.max(0, indexOfValue(form.batteryMode))
        onActivated: form.batteryMode = currentValue
    }
    QQC2.CheckBox {
        id: showModel
        Kirigami.FormData.label: i18n("Panel:")
        text: i18n("Show model name")
    }
    QQC2.CheckBox {
        id: showPercent
        text: i18n("Show battery percentage")
    }
    QQC2.SpinBox {
        id: lowLevel
        Kirigami.FormData.label: i18n("Low battery warning, %:")
        from: 0
        to: 100
    }
    QQC2.CheckBox {
        id: notifyLow
        text: i18n("Show a notification")
    }
    QQC2.SpinBox {
        id: staleSeconds
        Kirigami.FormData.label: i18n("Connection lost after, s:")
        from: 5
        to: 600
    }
    QQC2.Label {
        text: i18n("How long to wait past a missed update before the widget turns grey (Bluetooth off, station out of range or busy with the phone).")
        wrapMode: Text.WordWrap
        opacity: 0.7
        Layout.maximumWidth: Kirigami.Units.gridUnit * 22
    }
}
