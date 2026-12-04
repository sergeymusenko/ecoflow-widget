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
        reserve: plasmoid.configuration.reserveLevel
        device: plasmoid.configuration.device
        notifyLow: plasmoid.configuration.notifyLow
        monoBattery: plasmoid.configuration.batteryStyle === 1
        onLowBattery: notifier.send(soc)
    }

    PlasmaCore.DataSource {
        engine: "executable"
        // the file changes at most every update interval; read it a bit more often
        interval: Math.max(5, Math.min(plasmoid.configuration.updateInterval, 30)) * 1000
        connectedSources: [eco.command()]
        onNewData: eco.parse(data.stdout, data["exit code"])
    }


    // Desktop notification for low battery (freedesktop D-Bus; notify-send as fallback).
    PlasmaCore.DataSource {
        id: notifier
        engine: "executable"
        onNewData: disconnectSource(sourceName)
        function q(s) { return "'" + String(s).replace(/'/g, "") + "'" }
        function send(soc) {
            var title = i18n("%1: low battery", eco.model)
            var body = i18n("%1% left. Connect the charger.", soc)
            connectSource("gdbus call --session --dest org.freedesktop.Notifications"
                + " --object-path /org/freedesktop/Notifications"
                + " --method org.freedesktop.Notifications.Notify"
                + " 'EcoFlow' 0 'battery-caution' " + q(title) + " " + q(body) + " '[]' '{}' 15000"
                + " >/dev/null 2>&1 || notify-send -i battery-caution " + q(title) + " " + q(body))
        }
    }

    // Tell the service how often this widget wants fresh data (per station when one is chosen).
    PlasmaCore.DataSource {
        id: applier
        engine: "executable"
        onNewData: disconnectSource(sourceName)
        function apply() {
            var cmd = '"$HOME/.local/bin/ecoflow-river" interval ' + plasmoid.configuration.updateInterval
            if (plasmoid.configuration.device)
                cmd += " --station '" + plasmoid.configuration.device.replace(/[^A-Za-z0-9]/g, "") + "'"
            connectSource(cmd + " >/dev/null 2>&1")
        }
    }
    Connections {
        target: plasmoid.configuration
        function onUpdateIntervalChanged() { applier.apply() }
        function onDeviceChanged() { applier.apply() }
    }
    Component.onCompleted: applier.apply()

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
            batteryMode: plasmoid.configuration.batteryMode
            fontSize: plasmoid.configuration.fontSize
            fontBold: plasmoid.configuration.fontBold
        }
    }

    Plasmoid.fullRepresentation: FullView { m: eco }
}
