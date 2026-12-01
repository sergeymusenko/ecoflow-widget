// Plasma 5 entry point. All visuals live in the shared components.
import QtQuick 2.15
import QtQuick.Layouts 1.15
import org.kde.plasma.plasmoid 2.0
import org.kde.plasma.core 2.0 as PlasmaCore

Item {
    id: root

    Model {
        id: eco
        staleSeconds: plasmoid.configuration.staleSeconds
        lowLevel: plasmoid.configuration.lowLevel
        device: plasmoid.configuration.device
    }

    PlasmaCore.DataSource {
        engine: "executable"
        interval: 2000
        connectedSources: [eco.command()]
        onNewData: eco.parse(data.stdout, data["exit code"])
    }

    Timer {
        interval: 5000
        running: true
        repeat: true
        onTriggered: eco.now = Date.now() / 1000
    }

    Plasmoid.icon: eco.iconName
    Plasmoid.status: eco.low ? PlasmaCore.Types.NeedsAttentionStatus : PlasmaCore.Types.ActiveStatus
    Plasmoid.toolTipMainText: eco.model + (eco.hasSoc ? " — " + eco.soc + "%" : "")
    Plasmoid.toolTipSubText: eco.statusText

    Plasmoid.toolTipItem: Item {
        Layout.minimumWidth: tip.width + PlasmaCore.Units.largeSpacing * 2
        Layout.maximumWidth: Layout.minimumWidth
        Layout.minimumHeight: tip.implicitHeight + PlasmaCore.Units.largeSpacing * 2
        Layout.maximumHeight: Layout.minimumHeight

        BatteryCard {
            id: tip
            m: eco
            x: PlasmaCore.Units.largeSpacing
            y: PlasmaCore.Units.largeSpacing
            width: PlasmaCore.Units.gridUnit * 17
        }
    }

    Plasmoid.preferredRepresentation: Plasmoid.compactRepresentation

    Plasmoid.compactRepresentation: MouseArea {
        readonly property bool vertical: plasmoid.formFactor === PlasmaCore.Types.Vertical
        Layout.minimumWidth: vertical ? 0 : view.implicitWidth
        Layout.minimumHeight: vertical ? view.implicitHeight : 0
        Layout.preferredWidth: Layout.minimumWidth
        acceptedButtons: Qt.LeftButton
        onClicked: plasmoid.expanded = !plasmoid.expanded

        PanelView {
            id: view
            anchors.fill: parent
            m: eco
            vertical: parent.vertical
            showModel: plasmoid.configuration.showModel
            showPercent: plasmoid.configuration.showPercent
        }
    }

    Plasmoid.fullRepresentation: FullView { m: eco }
}
