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
    property int fontSize: 0          // pt for single-line text; 0 = system font size
    property bool fontBold: false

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
    readonly property bool noText: !modelOn && !percentOn
    // one line of text: use the system font like other panel text widgets, so sizes
    // and baselines line up with neighbours; two lines are scaled to fit the panel
    readonly property bool singleLine: percentOn && !modelOn
    readonly property font lineFont: Qt.font({
        family: Kirigami.Theme.defaultFont.family,
        pointSize: fontSize > 0 ? fontSize : Kirigami.Theme.defaultFont.pointSize,
        weight: fontBold ? Font.DemiBold : Font.Normal
    })
    readonly property font scaledFont: Qt.font({
        family: Kirigami.Theme.defaultFont.family,
        pixelSize: Math.max(10, Math.round(side * 0.44)),
        weight: fontBold ? Font.DemiBold : Font.Normal
    })
    // "behind" with no text on top: a bright horizontal battery alone in a square
    readonly property bool behind: batteryMode === 1 && !noText
    readonly property bool lonelyBehind: batteryMode === 1 && noText
    readonly property bool glyphLeft: batteryMode === 0
    readonly property real pad: Math.round(side * 0.12)
    // never narrower than a square, so a lone battery icon keeps a normal footprint
    readonly property real rowWidth: row.implicitWidth + (behind ? pad * 2 : 0)

    implicitWidth: vertical ? side : Math.max(side, rowWidth)
    implicitHeight: vertical ? column.implicitHeight : side

    // text with an optional dark halo (outline + soft drop), readable over the battery
    component ShadowText: Item {
        id: st
        property alias text: label.text
        property alias color: label.color
        property alias font: label.font
        property bool shadow: false
        readonly property real r: Math.max(1, Math.round(label.font.pixelSize / 14))
        implicitWidth: label.implicitWidth
        implicitHeight: label.implicitHeight
        Repeater {
            model: st.shadow ? [[-1, -1], [0, -1], [1, -1], [-1, 0], [1, 0], [-1, 1], [0, 1], [1, 1], [2, 2]] : []
            Text {
                x: modelData[0] * st.r
                y: modelData[1] * st.r
                text: label.text
                font: label.font
                color: Qt.rgba(0, 0, 0, modelData[0] === 2 ? 0.45 : 0.8)
            }
        }
        Text { id: label }
    }

    // ---- horizontal panel ---------------------------------------------------
    BatteryGlyph {
        visible: !panel.vertical && panel.lonelyBehind
        horizontal: true
        readonly property real h0: Math.round(panel.side * 0.52)
        x: Math.round((panel.width - width) / 2)
        y: Math.round((panel.height - h0) / 2)   // top edge where centring puts it ...
        width: Math.round(panel.side * 0.9)
        height: h0 + 1                           // ... and 1 px taller downwards
        level: panel.m.soc
        charging: panel.m.charging
        low: panel.m.low
        grey: panel.m.lost
        mono: panel.m.monoBattery
        boltOutline: false
        slimBolt: true
        twoTone: true
    }

    BatteryGlyph {
        visible: !panel.vertical && panel.behind
        horizontal: true
        readonly property real h0: Math.round(panel.side * 0.78)
        x: 0
        y: Math.round((panel.height - h0) / 2)   // top edge where centring puts it ...
        width: panel.rowWidth
        height: h0 + 1                           // ... and 1 px taller downwards
        level: panel.m.soc
        charging: panel.m.charging
        low: panel.m.low
        grey: panel.m.lost
        mono: panel.m.monoBattery
        boltOutline: false
        slimBolt: true
        twoTone: true
        faint: true
    }

    RowLayout {
        id: row
        visible: !panel.vertical
        anchors.verticalCenter: parent.verticalCenter
        x: panel.behind ? panel.pad : Math.max(0, (panel.width - row.implicitWidth) / 2)
        spacing: Math.round(panel.side * 0.12)

        BatteryGlyph {
            visible: panel.glyphLeft
            level: panel.m.soc
            charging: panel.m.charging
            low: panel.m.low
            grey: panel.m.lost
            mono: panel.m.monoBattery
            boltOutline: false
            slimBolt: true
            twoTone: true
            Layout.preferredHeight: Math.round(panel.side * 0.82)
            Layout.preferredWidth: Math.round(Layout.preferredHeight * 0.55)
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
                font.family: Kirigami.Theme.defaultFont.family
                font.pixelSize: Math.max(8, Math.round(panel.side * (panel.percentOn ? 0.26 : 0.4)))
            }
            ShadowText {
                visible: panel.percentOn
                shadow: panel.behind
                text: panel.m.hasSoc ? panel.m.soc + "%" : "—"
                color: panel.percentColor
                font: panel.singleLine ? panel.lineFont : panel.scaledFont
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
            mono: panel.m.monoBattery
            boltOutline: false
            slimBolt: true
            twoTone: true
            Layout.preferredWidth: Math.round(panel.side * 0.4)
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
