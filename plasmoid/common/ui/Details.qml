// Extended info under the card in the popup: power flows, ports, battery health.
import QtQuick 2.15
import QtQuick.Layouts 1.15
import org.kde.kirigami 2.15 as Kirigami

ColumnLayout {
    id: details

    property var m
    readonly property var d: m.d
    readonly property color fg: Kirigami.Theme.textColor
    readonly property real u: Kirigami.Units.gridUnit

    spacing: Math.round(u * 0.6)

    component Key: Text {
        color: Qt.rgba(details.fg.r, details.fg.g, details.fg.b, 0.65)
        font.pixelSize: details.u * 0.85
        Layout.fillWidth: true
    }
    component Val: Text {
        color: details.fg
        font.pixelSize: details.u * 0.85
        font.weight: Font.DemiBold
        Layout.alignment: Qt.AlignRight
    }
    component Header: Text {
        color: details.fg
        font.pixelSize: details.u * 0.95
        font.weight: Font.DemiBold
        Layout.columnSpan: 2
        Layout.topMargin: Math.round(details.u * 0.4)
    }

    GridLayout {
        visible: details.m.detailed
        opacity: details.m.dim ? 0.45 : 1.0
        columns: 2
        rowSpacing: Math.round(details.u * 0.15)
        columnSpacing: details.u
        Layout.fillWidth: true

        Header { text: i18n("Input") + "  ·  " + details.m.fmtW(details.d.in_w) }
        Key { text: i18n("AC") }
        Val { text: details.m.fmtW(details.d.ac_in_w) }
        Key { text: i18n("Solar") }
        Val { text: details.m.fmtW(details.d.solar_in_w) }
        Key { text: i18n("Car") }
        Val { text: details.m.fmtW(details.d.car_in_w) }

        Header { text: i18n("Output") + "  ·  " + details.m.fmtW(details.d.out_w) }
        Key { text: i18n("AC outlets (%1)", details.m.fmtOnOff(details.d.ac_on)) }
        Val { text: details.m.fmtW(details.d.ac_out_w) }
        Key { text: i18n("USB-C") }
        Val { text: details.m.fmtW(details.d.usbc_out_w) }
        Key { text: i18n("USB-A") }
        Val { text: details.m.fmtW(details.d.usba_out_w) }
        Key { text: i18n("12 V (%1)", details.m.fmtOnOff(details.d.dc12v_on)) }
        Val { text: details.m.fmtW(details.d.dc12v_out_w) }

        Header { text: i18n("Battery") }
        Key { text: i18n("Charge limits") }
        Val {
            text: (typeof details.d.soc_min === "number" && typeof details.d.soc_max === "number")
                  ? details.d.soc_min + "–" + details.d.soc_max + "%" : "—"
        }
        Key { text: i18n("Health") }
        Val { text: typeof details.d.soh === "number" ? details.d.soh + "%" : "—" }
        Key { text: i18n("Cycles") }
        Val { text: typeof details.d.cycles === "number" ? details.d.cycles : "—" }
    }

    Text {
        visible: !details.m.detailed && !!details.m.st.message
        text: details.m.st.message || ""
        color: Qt.rgba(details.fg.r, details.fg.g, details.fg.b, 0.6)
        font.pixelSize: details.u * 0.8
        wrapMode: Text.WordWrap
        Layout.fillWidth: true
    }

    Text {
        visible: details.m.fileOk && details.m.age >= 0
        text: i18n("Updated %1 s ago", details.m.age)
        color: Qt.rgba(details.fg.r, details.fg.g, details.fg.b, 0.45)
        font.pixelSize: details.u * 0.7
        Layout.alignment: Qt.AlignRight
    }
}
