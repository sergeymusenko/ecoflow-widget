// What sits in the panel. Battery glyph modes:
//   0 = left of the text (default), 1 = behind the text, 2 = hidden.
// Percentage colour: text colour while charging, green on battery, red when low,
// grey when the connection is lost (the glyph turns black-and-white too).
import QtQuick 2.15
import QtQuick.Layouts 1.15
import org.kde.kirigami 2.15 as Kirigami

Item {
    id: panel

    property var m
    property bool vertical: false
    property bool showModel: true
    property bool showPercent: true
    property int batteryMode: 0

    readonly property color fg: Kirigami.Theme.textColor
    readonly property bool dark: {
        var c = Kirigami.Theme.backgroundColor
        return (0.299 * c.r + 0.587 * c.g + 0.114 * c.b) < 0.5
    }
    readonly property color percentColor: {
        if (m.lost)
            return Kirigami.Theme.disabledTextColor
        if (m.charging)
            return fg
        if (m.low)
            return dark ? "#ff5f52" : "#d8382c"
        return dark ? "#2bd96b" : "#15803d"
    }
    readonly property color modelColor: m.lost ? Kirigami.Theme.disabledTextColor
                                               : Qt.rgba(fg.r, fg.g, fg.b, 0.75)

    // something must stay visible: with everything switched off, show the percentage
    readonly property bool percentOn: showPercent || (!showModel && batteryMode === 2)
    readonly property bool modelOn: showModel && !vertical
    readonly property real side: vertical ? width : height
    readonly property bool behind: batteryMode === 1
    readonly property real pad: Math.round(side * 0.12)

    implicitWidth: vertical ? side : row.implicitWidth + (behind ? pad * 2 : 0)
    implicitHeight: vertical ? column.implicitHeight : side

    // text with an optional 1px shadow, for legibility over the battery fill
    component ShadowText: Item {
        property alias text: label.text
        property alias color: label.color
        property alias font: label.font
        property bool shadow: false
        implicitWidth: label.implicitWidth
        implicitHeight: label.implicitHeight
        Text {
            visible: parent.shadow
            x: 1
            y: 1
            text: label.text
            font: label.font
            color: Qt.rgba(0, 0, 0, 0.75)
        }
        Text { id: label }
    }

    // ---- horizontal panel ---------------------------------------------------
    BatteryGlyph {
        visible: !panel.vertical && panel.behind
        horizontal: true
        anchors.verticalCenter: parent.verticalCenter
        x: 0
        width: panel.implicitWidth
        height: panel.side * 0.78
        level: panel.m.soc
        charging: panel.m.charging
        low: panel.m.low
        grey: panel.m.lost
        opacity: 0.85
    }

    RowLayout {
        id: row
        visible: !panel.vertical
        anchors.verticalCenter: parent.verticalCenter
        x: panel.behind ? panel.pad : 0
        spacing: Math.round(panel.side * 0.12)

        BatteryGlyph {
            visible: panel.batteryMode === 0
            level: panel.m.soc
            charging: panel.m.charging
            low: panel.m.low
            grey: panel.m.lost
            Layout.preferredHeight: Math.round(panel.side * 0.6)
            Layout.preferredWidth: Math.round(Layout.preferredHeight * 0.56)
            Layout.alignment: Qt.AlignVCenter
        }

        ColumnLayout {
            visible: panel.modelOn || panel.percentOn
            spacing: -Math.round(panel.side * 0.04)
            Layout.alignment: Qt.AlignVCenter

            ShadowText {
                visible: panel.modelOn
                shadow: panel.behind
                text: panel.m.model
                color: panel.behind && !panel.m.lost ? "white" : panel.modelColor
                font.pixelSize: Math.max(8, Math.round(panel.side * (panel.percentOn ? 0.26 : 0.4)))
            }
            ShadowText {
                visible: panel.percentOn
                shadow: panel.behind
                text: panel.m.hasSoc ? panel.m.soc + "%" : "—"
                color: panel.percentColor
                font.pixelSize: Math.max(10, Math.round(panel.side * (panel.modelOn ? 0.44 : 0.56)))
                font.weight: Font.DemiBold
            }
        }
    }

    // ---- vertical panel: battery above the percentage --------------------------
    ColumnLayout {
        id: column
        visible: panel.vertical
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: 0

        BatteryGlyph {
            visible: panel.batteryMode !== 2
            level: panel.m.soc
            charging: panel.m.charging
            low: panel.m.low
            grey: panel.m.lost
            Layout.preferredWidth: Math.round(panel.side * 0.36)
            Layout.preferredHeight: Math.round(Layout.preferredWidth * 1.75)
            Layout.alignment: Qt.AlignHCenter
        }
        Text {
            visible: panel.percentOn
            text: panel.m.hasSoc ? panel.m.soc + "%" : "—"
            color: panel.percentColor
            font.pixelSize: Math.max(8, Math.round(panel.side * 0.28))
            font.weight: Font.DemiBold
            Layout.alignment: Qt.AlignHCenter
        }
    }
}
