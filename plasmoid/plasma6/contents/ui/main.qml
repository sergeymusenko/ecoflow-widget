// Plasma 6 entry point. All visuals live in the shared components.
import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasma5support as P5Support
import org.kde.kirigami as Kirigami

PlasmoidItem {
    id: root

    Model {
        id: eco
        staleSeconds: Plasmoid.configuration.staleSeconds
        lowLevel: Plasmoid.configuration.lowLevel
        device: Plasmoid.configuration.device
    }

    P5Support.DataSource {
        engine: "executable"
        interval: 2000
        connectedSources: [eco.command()]
        onNewData: (sourceName, data) => eco.parse(data.stdout, data["exit code"])
    }

    Timer {
        interval: 5000
        running: true
        repeat: true
        onTriggered: eco.now = Date.now() / 1000
    }

    Plasmoid.icon: eco.iconName
    Plasmoid.status: eco.low ? PlasmaCore.Types.NeedsAttentionStatus : PlasmaCore.Types.ActiveStatus
    toolTipMainText: eco.model + (eco.hasSoc ? " — " + eco.soc + "%" : "")
    toolTipSubText: eco.statusText

    toolTipItem: Item {
        Layout.minimumWidth: tip.width + Kirigami.Units.largeSpacing * 2
        Layout.maximumWidth: Layout.minimumWidth
        Layout.minimumHeight: tip.implicitHeight + Kirigami.Units.largeSpacing * 2
        Layout.maximumHeight: Layout.minimumHeight

        BatteryCard {
            id: tip
            m: eco
            x: Kirigami.Units.largeSpacing
            y: Kirigami.Units.largeSpacing
            width: Kirigami.Units.gridUnit * 17
        }
    }

    preferredRepresentation: compactRepresentation

    compactRepresentation: MouseArea {
        readonly property bool vertical: Plasmoid.formFactor === PlasmaCore.Types.Vertical
        Layout.minimumWidth: vertical ? 0 : view.implicitWidth
        Layout.minimumHeight: vertical ? view.implicitHeight : 0
        Layout.preferredWidth: Layout.minimumWidth
        acceptedButtons: Qt.LeftButton
        onClicked: root.expanded = !root.expanded

        PanelView {
            id: view
            anchors.fill: parent
            m: eco
            vertical: parent.vertical
            showModel: Plasmoid.configuration.showModel
            showPercent: Plasmoid.configuration.showPercent
        }
    }

    fullRepresentation: FullView { m: eco }
}
