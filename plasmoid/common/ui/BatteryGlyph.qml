// Battery drawn in the style of the EcoFlow app: dark shell, cap, coloured fill,
// bolt while charging. Vertical (cap on top) or horizontal (cap on the right).
// `grey` renders it black-and-white for "connection lost".
import QtQuick 2.15
import org.kde.kirigami 2.15 as Kirigami

Item {
    id: glyph

    property int level: -1          // 0..100, -1 = unknown
    property bool charging: false
    property bool low: false
    property bool grey: false
    property bool horizontal: false

    readonly property color fg: Kirigami.Theme.textColor
    readonly property bool dark: {
        var c = Kirigami.Theme.backgroundColor
        return (0.299 * c.r + 0.587 * c.g + 0.114 * c.b) < 0.5
    }
    readonly property color fillColor: grey ? (dark ? "#9a9a9a" : "#7a7a7a")
                                     : low ? (dark ? "#ff5f52" : "#d8382c")
                                           : (dark ? "#20d25f" : "#16a34a")
    readonly property real thin: horizontal ? height : width
    readonly property real stroke: Math.max(1, Math.round(thin * 0.06))

    implicitWidth: Kirigami.Units.gridUnit * 3
    implicitHeight: implicitWidth * 1.75

    // cap
    Rectangle {
        x: glyph.horizontal ? glyph.width - width : (glyph.width - width) / 2
        y: glyph.horizontal ? (glyph.height - height) / 2 : 0
        width: glyph.horizontal ? Math.max(2, glyph.width * 0.045) : glyph.width * 0.42
        height: glyph.horizontal ? glyph.height * 0.42 : Math.max(2, glyph.height * 0.055)
        radius: Math.min(width, height) / 2
        color: Qt.rgba(glyph.fg.r, glyph.fg.g, glyph.fg.b, 0.35)
    }

    // shell
    Rectangle {
        id: shell
        x: 0
        y: glyph.horizontal ? 0 : glyph.height - height
        width: glyph.horizontal ? glyph.width * 0.95 : glyph.width
        height: glyph.horizontal ? glyph.height : glyph.height * 0.92
        radius: glyph.thin * 0.14
        color: glyph.dark ? Qt.rgba(0, 0, 0, 0.35) : Qt.rgba(0, 0, 0, 0.06)
        border.width: glyph.stroke
        border.color: Qt.rgba(glyph.fg.r, glyph.fg.g, glyph.fg.b, glyph.dark ? 0.22 : 0.30)

        // fill: grows from the bottom (vertical) or from the left (horizontal)
        Rectangle {
            readonly property real inset: glyph.stroke * 2
            readonly property real frac: Math.min(100, Math.max(0, glyph.level)) / 100
            visible: glyph.level >= 0
            x: inset
            y: glyph.horizontal ? inset : shell.height - inset - height
            width: glyph.horizontal ? Math.max(glyph.level > 0 ? radius * 2 : 0, (shell.width - inset * 2) * frac)
                                    : shell.width - inset * 2
            height: glyph.horizontal ? shell.height - inset * 2
                                     : Math.max(glyph.level > 0 ? radius * 2 : 0, (shell.height - inset * 2) * frac)
            radius: shell.radius * 0.55
            color: glyph.fillColor

            Behavior on width { NumberAnimation { duration: 400; easing.type: Easing.OutCubic } }
            Behavior on height { NumberAnimation { duration: 400; easing.type: Easing.OutCubic } }
        }

        // unknown
        Text {
            visible: glyph.level < 0
            anchors.centerIn: parent
            text: "?"
            color: Qt.rgba(glyph.fg.r, glyph.fg.g, glyph.fg.b, 0.5)
            font.pixelSize: glyph.thin * 0.6
            font.bold: true
        }

        // bolt
        Canvas {
            id: bolt
            visible: glyph.charging && !glyph.grey
            anchors.centerIn: parent
            width: glyph.horizontal ? shell.height * 0.45 : shell.width * 0.5
            height: glyph.horizontal ? shell.height * 0.75 : shell.height * 0.45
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
