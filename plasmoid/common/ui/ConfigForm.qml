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
    property int batteryStyle: 0
    property alias notifyLow: notifyLow.checked
    property alias reserveLevel: reserveLevel.value
    property alias showModel: showModel.checked
    property alias showPercent: showPercent.checked
    // 0 in the config means "system size"; the spin box shows the real number instead
    property int fontSize: 0
    readonly property int systemFontSize: Math.round(Kirigami.Theme.defaultFont.pointSize)
    property alias fontBold: fontBold.checked
    property alias lowLevel: lowLevel.value
    property alias staleSeconds: staleSeconds.value
    property string devicesJson: ""

    // Combo boxes map index <-> value with plain arrays: ComboBox.indexOfValue()
    // runs before the model is populated on Qt 5 and silently returns -1.
    readonly property var deviceValues: {
        var list = [""]
        try {
            var devs = JSON.parse(devicesJson).devices || []
            for (var i = 0; i < devs.length; i++)
                list.push(devs[i].serial)
        } catch (e) {
            // service not running yet: only "Automatic" and the saved choice
        }
        if (device && list.indexOf(device) < 0)
            list.push(device)
        return list
    }
    readonly property var deviceLabels: {
        var names = {}
        try {
            var devs = JSON.parse(devicesJson).devices || []
            for (var i = 0; i < devs.length; i++)
                names[devs[i].serial] = devs[i].model + "  ·  " + devs[i].serial
        } catch (e) {
        }
        return deviceValues.map(function (v) {
            if (v === "")
                return i18n("Automatic (first station found)")
            return names[v] || i18n("%1 (not in range)", v)
        })
    }
    readonly property var intervalValues: [5, 10, 15, 30, 60, 120, 300, 600]

    // limited mode hint: no account linked, or the chosen station rejected it
    readonly property string limitedHint: {
        var all
        try {
            all = JSON.parse(devicesJson)
        } catch (e) {
            return ""
        }
        if (all.account_linked === false)
            return i18n("Limited mode: battery level only. For power, time left and ports, link your EcoFlow app account once in a terminal:")
        var devs = all.devices || []
        for (var i = 0; i < devs.length; i++) {
            if ((device === "" || devs[i].serial === device) && devs[i].status === "auth_error")
                return i18n("Limited mode: the station %1 rejected the linked account (bound to another one?). Link the right account in a terminal:", devs[i].serial)
            if (device === "" )
                break
        }
        return ""
    }

    QQC2.ComboBox {
        Kirigami.FormData.label: i18n("Station:")
        model: form.deviceLabels
        currentIndex: Math.max(0, form.deviceValues.indexOf(form.device))
        onActivated: function (index) { form.device = form.deviceValues[index] }
    }
    QQC2.Label {
        visible: form.limitedHint !== ""
        text: form.limitedHint
        wrapMode: Text.WordWrap
        Layout.fillWidth: true
    }
    QQC2.TextField {
        visible: form.limitedHint !== ""
        readOnly: true
        text: "ecoflow-river login"
        font.family: "monospace"
        selectByMouse: true
        Layout.maximumWidth: Kirigami.Units.gridUnit * 22
    }
    QQC2.Label {
        text: i18n("Each widget can show its own station. Add the widget again for another one.")
        wrapMode: Text.WordWrap
        opacity: 0.7
        Layout.fillWidth: true
    }

    QQC2.ComboBox {
        Kirigami.FormData.label: i18n("Update every:")
        model: [
            i18n("5 seconds (live)"), i18n("10 seconds (live)"), i18n("15 seconds (live)"),
            i18n("30 seconds"), i18n("1 minute"), i18n("2 minutes"),
            i18n("5 minutes"), i18n("10 minutes")
        ]
        currentIndex: Math.max(0, form.intervalValues.indexOf(form.updateInterval))
        onActivated: function (index) { form.updateInterval = form.intervalValues[index] }
    }
    QQC2.Label {
        text: i18n("Live keeps the Bluetooth link open: near real time, but uses more power and keeps the phone app from connecting over Bluetooth. Slower rates connect only briefly.")
        wrapMode: Text.WordWrap
        opacity: 0.7
        Layout.fillWidth: true
    }

    Item { Kirigami.FormData.isSection: true }

    QQC2.ComboBox {
        Kirigami.FormData.label: i18n("Battery icon:")
        model: [i18n("Left of the text"), i18n("Behind the text"), i18n("Hidden")]
        currentIndex: form.batteryMode
        onActivated: function (index) { form.batteryMode = index }
    }
    QQC2.ComboBox {
        Kirigami.FormData.label: i18n("Battery style:")
        model: [i18n("Colour"), i18n("Monochrome (for black-and-white icon themes)")]
        currentIndex: form.batteryStyle
        onActivated: function (index) { form.batteryStyle = index }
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
    RowLayout {
        Kirigami.FormData.label: i18n("Font size, pt:")
        spacing: Kirigami.Units.largeSpacing
        QQC2.SpinBox {
            id: fontSizeBox
            from: 6
            to: 48
            value: form.fontSize > 0 ? form.fontSize : form.systemFontSize
            onValueModified: form.fontSize = value
        }
        QQC2.CheckBox {
            id: fontBold
            text: i18n("Bold")
        }
    }
    QQC2.Label {
        text: i18n("Applies when only the percentage is shown, so it lines up with other text widgets in the panel.")
        wrapMode: Text.WordWrap
        opacity: 0.7
        Layout.fillWidth: true
    }
    RowLayout {
        Kirigami.FormData.label: i18n("Low battery warning, %:")
        spacing: Kirigami.Units.largeSpacing
        QQC2.SpinBox {
            id: lowLevel
            from: 0
            to: 100
        }
        QQC2.CheckBox {
            id: notifyLow
            text: i18n("Show a notification")
        }
    }
    QQC2.SpinBox {
        id: reserveLevel
        Kirigami.FormData.label: i18n("Discharge stops at, %:")
        from: 0
        to: 50
        enabled: form.limitedHint !== ""
    }
    QQC2.Label {
        text: form.limitedHint !== ""
              ? i18n("The station's lower charge limit. The time left on battery is counted down to this level.")
              : i18n("Full mode: the station reports the time left itself, using its own charge limits.")
        wrapMode: Text.WordWrap
        opacity: 0.7
        Layout.fillWidth: true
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
        Layout.fillWidth: true
    }
}
