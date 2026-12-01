// Vertical battery drawn in the style of the EcoFlow app: dark shell, cap on top,
// green fill from the bottom, bolt while charging. Adapts to light/dark themes.
import QtQuick 2.15
import org.kde.kirigami 2.15 as Kirigami

Item {
    id: glyph

    property int level: -1          // 0..100, -1 = unknown
    property bool charging: false
    property bool low: false

    readonly property color fg: Kirigami.Theme.textColor
    readonly property bool dark: {
        var c = Kirigami.Theme.backgroundColor
        return (0.299 * c.r + 0.587 * c.g + 0.114 * c.b) < 0.5
    }
    readonly property color fillColor: low ? (dark ? "#ff5f52" : "#d8382c")
                                           : (dark ? "#20d25f" : "#16a34a")
    readonly property real stroke: Math.max(1, Math.round(width * 0.06))

    implicitWidth: Kirigami.Units.gridUnit * 3
    implicitHeight: implicitWidth * 1.75

    // cap
    Rectangle {
        anchors.horizontalCenter: parent.horizontalCenter
        y: 0
        width: parent.width * 0.42
        height: Math.max(2, parent.height * 0.055)
        radius: height / 2
        color: Qt.rgba(glyph.fg.r, glyph.fg.g, glyph.fg.b, 0.35)
    }

    // shell
    Rectangle {
        id: shell
        anchors.bottom: parent.bottom
        width: parent.width
        height: parent.height * 0.92
        radius: width * 0.14
        color: glyph.dark ? Qt.rgba(0, 0, 0, 0.35) : Qt.rgba(0, 0, 0, 0.06)
        border.width: glyph.stroke
        border.color: Qt.rgba(glyph.fg.r, glyph.fg.g, glyph.fg.b, glyph.dark ? 0.22 : 0.30)

        // fill
        Rectangle {
            readonly property real inset: glyph.stroke * 2
            readonly property real full: shell.height - inset * 2
            visible: glyph.level >= 0
            anchors.bottom: parent.bottom
            anchors.bottomMargin: inset
            anchors.horizontalCenter: parent.horizontalCenter
            width: shell.width - inset * 2
            height: Math.max(glyph.level > 0 ? radius * 2 : 0, full * Math.min(100, glyph.level) / 100)
            radius: shell.radius * 0.55
            color: glyph.fillColor

            Behavior on height { NumberAnimation { duration: 400; easing.type: Easing.OutCubic } }
        }

        // unknown
        Text {
            visible: glyph.level < 0
            anchors.centerIn: parent
            text: "?"
            color: Qt.rgba(glyph.fg.r, glyph.fg.g, glyph.fg.b, 0.5)
            font.pixelSize: shell.width * 0.6
            font.bold: true
        }

        // bolt
        Canvas {
            id: bolt
            visible: glyph.charging
            anchors.centerIn: parent
            width: shell.width * 0.5
            height: shell.height * 0.45
            onPaint: {
                var c = getContext("2d")
                c.reset()
                c.fillStyle = glyph.dark ? "#ffffff" : "#1b1b1b"
                c.strokeStyle = glyph.fillColor
                c.lineWidth = Math.max(1, width * 0.08)
                c.beginPath()
                c.moveTo(width * 0.62, 0)
                c.lineTo(width * 0.08, height * 0.58)
                c.lineTo(width * 0.46, height * 0.58)
                c.lineTo(width * 0.36, height)
                c.lineTo(width * 0.92, height * 0.40)
                c.lineTo(width * 0.54, height * 0.40)
                c.closePath()
                c.fill()
                c.stroke()
            }
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            Connections {
                target: glyph
                function onDarkChanged() { bolt.requestPaint() }
                function onFillColorChanged() { bolt.requestPaint() }
            }
        }
    }
}
