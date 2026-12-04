// The "Battery" card from the EcoFlow app: model, battery, big %, time left, temperature.
import QtQuick 2.15
import QtQuick.Layouts 1.15
import org.kde.kirigami 2.15 as Kirigami

ColumnLayout {
    id: card

    property var m

    readonly property color fg: Kirigami.Theme.textColor
    readonly property color dim: Qt.rgba(fg.r, fg.g, fg.b, 0.6)
    readonly property real u: Kirigami.Units.gridUnit

    spacing: Math.round(u * 0.5)

    component Num: Text {
        color: card.fg
        font.pixelSize: card.u * 1.5
        font.weight: Font.Normal
    }
    component Unit: Text {
        color: card.fg
        font.pixelSize: card.u * 0.85
    }

    // clock icon: ring + two hands
    component ClockIcon: Item {
        width: card.u * 1.1
        height: width
        Rectangle {
            anchors.fill: parent
            radius: width / 2
            color: "transparent"
            border.width: Math.max(1, width * 0.1)
            border.color: card.dim
        }
        Rectangle {  // hour hand
            x: parent.width / 2 - width / 2
            y: parent.height * 0.22
            width: Math.max(1, parent.width * 0.1)
            height: parent.height * 0.3
            color: card.dim
        }
        Rectangle {  // minute hand
            x: parent.width / 2
            y: parent.height / 2 - height / 2
            width: parent.width * 0.26
            height: Math.max(1, parent.width * 0.1)
            color: card.dim
        }
    }

    // thermometer icon: tube + bulb
    component ThermoIcon: Item {
        width: card.u * 0.6
        height: card.u * 1.1
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            width: parent.width * 0.5
            height: parent.height * 0.75
            radius: width / 2
            color: "transparent"
            border.width: Math.max(1, parent.width * 0.14)
            border.color: card.dim
        }
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            width: parent.width * 0.85
            height: width
            radius: width / 2
            color: card.dim
        }
    }

    Text {
        text: card.m.model.replace(/^River/, "RIVER")
        color: card.fg
        font.pixelSize: card.u * 1.05
        Layout.fillWidth: true
        elide: Text.ElideRight
    }

    RowLayout {
        spacing: Math.round(card.u * 1.6)
        Layout.fillWidth: true

        BatteryGlyph {
            level: card.m.soc
            charging: card.m.charging
            low: card.m.low
            grey: card.m.lost
            mono: card.m.monoBattery
            Layout.preferredWidth: card.u * 3.6
            Layout.preferredHeight: card.u * 6.2
        }

        ColumnLayout {
            spacing: Math.round(card.u * 0.3)
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignBottom

            Row {
                spacing: Math.round(card.u * 0.2)
                Text {
                    id: big
                    text: card.m.hasSoc ? card.m.soc : "—"
                    color: card.m.lost ? Kirigami.Theme.disabledTextColor
                           : (card.m.low ? Kirigami.Theme.negativeTextColor : card.fg)
                    font.pixelSize: card.u * 3.6
                    font.weight: Font.Light
                }
                Text {
                    text: "%"
                    color: card.fg
                    font.pixelSize: card.u * 1.1
                    anchors.baseline: big.baseline
                }
            }

            RowLayout {
                spacing: Math.round(card.u * 0.35)
                Layout.fillWidth: true

                ClockIcon { Layout.alignment: Qt.AlignVCenter }
                Row {
                    visible: card.m.remainMin >= 0
                    Unit {
                        // estimated from the % trend, not reported by the station
                        visible: card.m.remainEstimated
                        text: "≈"
                        anchors.baseline: hh.baseline
                    }
                    spacing: Math.round(card.u * 0.15)
                    Num { id: hh; text: card.m.pad2(Math.floor(card.m.remainMin / 60)) }
                    Unit { text: i18nc("hours, short", "h"); anchors.baseline: hh.baseline }
                    Item { width: card.u * 0.15; height: 1 }
                    Num { text: card.m.pad2(card.m.remainMin % 60) }
                    Unit { text: i18nc("minutes, short", "min"); anchors.baseline: hh.baseline }
                }
                Num {
                    visible: card.m.remainMin < 0
                    text: "—"
                    color: card.dim
                }

                Item { Layout.fillWidth: true; Layout.minimumWidth: card.u }

                ThermoIcon { Layout.alignment: Qt.AlignVCenter }
                Text {
                    text: typeof card.m.d.temp_c === "number" && card.m.detailed ? card.m.d.temp_c + "°C" : "—"
                    color: card.dim
                    font.pixelSize: card.u * 0.95
                }
            }

            Text {
                visible: card.m.remainMin >= 0
                text: card.m.remainToFull ? i18n("until fully charged") : i18n("until discharged")
                color: card.dim
                font.pixelSize: card.u * 0.75
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 1
                color: Qt.rgba(card.fg.r, card.fg.g, card.fg.b, 0.2)
            }
        }
    }

    Text {
        text: card.m.statusText
        color: card.dim
        font.pixelSize: card.u * 0.85
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
    }
}
