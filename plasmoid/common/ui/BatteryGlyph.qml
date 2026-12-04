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
    property bool mono: false       // theme text colour only (monochrome tray themes)
    property bool faint: false      // behind text: translucent gradient fill, quiet shell
    property bool boltOutline: true // contrasting edge on the bolt (off for tiny panel icons)
    property bool slimBolt: false   // small panel icon: narrower bolt with a 1 px outline
    property bool twoTone: false    // true: bolt colour follows the fill edge; false: solid black

    readonly property color fg: Kirigami.Theme.textColor
    readonly property bool dark: {
        var c = Kirigami.Theme.backgroundColor
        return (0.299 * c.r + 0.587 * c.g + 0.114 * c.b) < 0.5
    }
    readonly property color fillColor: grey ? (dark ? "#9a9a9a" : "#7a7a7a")
                                     : mono ? fg
                                     : low ? (dark ? "#ff5f52" : "#d8382c")
                                           : (dark ? "#20d25f" : "#16a34a")
    function alpha(c, a) { return Qt.rgba(c.r, c.g, c.b, a) }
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
        color: glyph.faint ? "transparent" : (glyph.dark ? Qt.rgba(0, 0, 0, 0.35) : Qt.rgba(0, 0, 0, 0.06))
        border.width: glyph.stroke
        border.color: glyph.alpha(glyph.fg, glyph.faint ? 0.35 : (glyph.mono ? 0.55 : (glyph.dark ? 0.22 : 0.30)))

        // fill: grows from the bottom (vertical) or from the left (horizontal)
        Rectangle {
            id: fillRect
            onXChanged: bolt.requestPaint()
            onYChanged: bolt.requestPaint()
            onWidthChanged: bolt.requestPaint()
            onHeightChanged: bolt.requestPaint()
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
            color: glyph.mono && !glyph.faint ? glyph.alpha(glyph.fillColor, 0.85) : glyph.fillColor
            // behind text: fade along the fill so the digits on top stay readable
            gradient: glyph.faint ? fade : null
            Gradient {
                id: fade
                orientation: glyph.horizontal ? Gradient.Horizontal : Gradient.Vertical
                GradientStop { position: 0.0; color: glyph.alpha(glyph.fillColor, 0.8) }
                GradientStop { position: 1.0; color: glyph.alpha(glyph.fillColor, 0.5) }
            }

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
            visible: glyph.charging && !glyph.grey && !glyph.faint
            anchors.centerIn: parent
            // large enough to read on a small panel icon
            // panel icons (no outline) get a slimmer bolt; the card keeps the wide one
            width: glyph.horizontal ? shell.height * (glyph.slimBolt ? 0.46 : 0.62)
                                    : shell.width * (glyph.slimBolt ? 0.58 : 0.78)
            height: glyph.horizontal ? shell.height * 0.92 : Math.min(shell.height * 0.6, width * 1.6)
            // Two-tone: black where the bolt sits over the coloured fill, theme text colour
            // where it sits over the empty part, so it stays visible at any level.
            onPaint: {
                var c = getContext("2d")
                c.reset()
                c.lineWidth = glyph.slimBolt ? 1 : Math.max(1.5, width * 0.1)
                c.lineJoin = "round"

                // the fill's rectangle in this canvas' coordinates
                var fx = fillRect.visible ? fillRect.x - x : 0
                var fy = fillRect.visible ? fillRect.y - y : height
                var fw = fillRect.visible ? fillRect.width : 0
                var fh = fillRect.visible ? fillRect.height : 0
                var fg = Kirigami.Theme.textColor
                var onFill = glyph.mono ? Kirigami.Theme.backgroundColor : "#000000"
                var parts = [
                    // [clip x, y, w, h, bolt colour, outline colour]
                    [fx, fy, fw, fh, onFill, "rgba(255,255,255,0.6)"],
                    [0, 0, width, height, fg, glyph.dark ? "rgba(0,0,0,0.7)" : "rgba(255,255,255,0.8)"]
                ]
                if (!glyph.twoTone)   // small panel icon: one solid black bolt, no clipping
                    // bolt contrasts with the fill, its outline with the bolt:
                    // colour fill -> black bolt, light edge; monochrome fill (= text
                    // colour) -> bolt in the background colour, edge in the text colour
                    parts = [[0, 0, width, height,
                              glyph.mono ? Kirigami.Theme.backgroundColor : "#000000",
                              glyph.mono ? Kirigami.Theme.textColor
                                         : (glyph.slimBolt ? "rgba(255,255,255,0.85)" : "rgba(255,255,255,0.6)")]]
                for (var i = 0; i < parts.length; i++) {
                    var p = parts[i]
                    c.save()
                    c.beginPath()
                    if (i === 0) {
                        c.rect(p[0], p[1], p[2], p[3])   // solid mode: the whole canvas
                    } else {
                        // everything outside the fill: odd-even rule turns the inner rect into a hole
                        c.fillRule = Qt.OddEvenFill
                        c.rect(0, 0, width, height)
                        if (fw > 0 && fh > 0)
                            c.rect(fx, fy, fw, fh)
                    }
                    c.clip()
                    c.fillStyle = p[4]
                    c.strokeStyle = p[5]
                    c.beginPath()
                    c.moveTo(width * 0.62, 0)
                    c.lineTo(width * 0.08, height * 0.58)
                    c.lineTo(width * 0.46, height * 0.58)
                    c.lineTo(width * 0.36, height)
                    c.lineTo(width * 0.92, height * 0.40)
                    c.lineTo(width * 0.54, height * 0.40)
                    c.closePath()
                    c.fill()
                    if (glyph.boltOutline)
                        c.stroke()
                    c.restore()
                }
            }
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            Connections {
                target: glyph
                function onDarkChanged() { bolt.requestPaint() }
                function onFillColorChanged() { bolt.requestPaint() }
                function onBoltOutlineChanged() { bolt.requestPaint() }
                function onMonoChanged() { bolt.requestPaint() }
                function onTwoToneChanged() { bolt.requestPaint() }
                function onSlimBoltChanged() { bolt.requestPaint() }
            }
        }
    }
}
