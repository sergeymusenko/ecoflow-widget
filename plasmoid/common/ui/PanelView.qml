// What sits in the panel: battery glyph, model name and a big percentage.
import QtQuick 2.15
import QtQuick.Layouts 1.15
import org.kde.kirigami 2.15 as Kirigami

Item {
    id: panel

    property var m
    property bool vertical: false
    property bool showModel: true
    property bool showPercent: true

    readonly property color fg: Kirigami.Theme.textColor
    // the shorter side of the panel drives all sizes
    readonly property real side: vertical ? width : height

    // stale data (Bluetooth off, station gone): keep the last value, dimmed
    opacity: m.dim ? 0.45 : 1.0

    implicitWidth: vertical ? side : row.implicitWidth
    implicitHeight: vertical ? column.implicitHeight : side

    // horizontal panel: [battery] RIVER 2 Pro / 75%
    RowLayout {
        id: row
        visible: !panel.vertical
        anchors.verticalCenter: parent.verticalCenter
        spacing: Math.round(panel.side * 0.15)

        BatteryGlyph {
            level: panel.m.soc
            charging: panel.m.charging
            low: panel.m.low
            Layout.preferredHeight: panel.side * 0.82
            Layout.preferredWidth: Layout.preferredHeight * 0.55
            Layout.alignment: Qt.AlignVCenter
        }

        ColumnLayout {
            visible: panel.showModel || panel.showPercent
            spacing: -Math.round(panel.side * 0.04)
            Layout.alignment: Qt.AlignVCenter

            Text {
                visible: panel.showModel
                text: panel.m.model
                color: panel.fg
                opacity: 0.75
                font.pixelSize: Math.max(8, Math.round(panel.side * (panel.showPercent ? 0.27 : 0.4)))
            }
            Text {
                visible: panel.showPercent
                text: panel.m.hasSoc ? panel.m.soc + "%" : "—"
                color: panel.m.low ? Kirigami.Theme.negativeTextColor : panel.fg
                font.pixelSize: Math.max(10, Math.round(panel.side * (panel.showModel ? 0.46 : 0.6)))
                font.weight: Font.DemiBold
            }
        }
    }

    // vertical panel: battery above the percentage
    ColumnLayout {
        id: column
        visible: panel.vertical
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: 0

        BatteryGlyph {
            level: panel.m.soc
            charging: panel.m.charging
            low: panel.m.low
            Layout.preferredWidth: panel.side * 0.4
            Layout.preferredHeight: Layout.preferredWidth * 1.75
            Layout.alignment: Qt.AlignHCenter
        }
        Text {
            visible: panel.showPercent
            text: panel.m.hasSoc ? panel.m.soc + "%" : "—"
            color: panel.m.low ? Kirigami.Theme.negativeTextColor : panel.fg
            font.pixelSize: Math.max(8, Math.round(panel.side * 0.28))
            font.weight: Font.DemiBold
            Layout.alignment: Qt.AlignHCenter
        }
    }
}
