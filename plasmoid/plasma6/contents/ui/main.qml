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
        reserve: Plasmoid.configuration.reserveLevel
        device: Plasmoid.configuration.device
        notifyLow: Plasmoid.configuration.notifyLow
        monoBattery: Plasmoid.configuration.batteryStyle === 1
        onLowBattery: notifier.send(soc)
    }

    P5Support.DataSource {
        engine: "executable"
        // the file changes at most every update interval; read it a bit more often
        interval: Math.max(5, Math.min(Plasmoid.configuration.updateInterval, 30)) * 1000
        connectedSources: [eco.command()]
        onNewData: (sourceName, data) => eco.parse(data.stdout, data["exit code"])
    }


    // Desktop notification for low battery (freedesktop D-Bus; notify-send as fallback).
    P5Support.DataSource {
        id: notifier
        engine: "executable"
        onNewData: (sourceName, data) => disconnectSource(sourceName)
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
    P5Support.DataSource {
        id: applier
        engine: "executable"
        onNewData: (sourceName, data) => disconnectSource(sourceName)
        function apply() {
            var cmd = '"$HOME/.local/bin/ecoflow-river" interval ' + Plasmoid.configuration.updateInterval
            if (Plasmoid.configuration.device)
                cmd += " --station '" + Plasmoid.configuration.device.replace(/[^A-Za-z0-9]/g, "") + "'"
            connectSource(cmd + " >/dev/null 2>&1")
        }
    }
    Connections {
        target: Plasmoid.configuration
        function onUpdateIntervalChanged() { applier.apply() }
        function onDeviceChanged() { applier.apply() }
    }
    Component.onCompleted: applier.apply()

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
            batteryMode: Plasmoid.configuration.batteryMode
            fontSize: Plasmoid.configuration.fontSize
            fontBold: Plasmoid.configuration.fontBold
        }
    }

    fullRepresentation: FullView { m: eco }
}
