// Popup content: the app-style card plus extended details.
import QtQuick 2.15
import QtQuick.Layouts 1.15
import org.kde.kirigami 2.15 as Kirigami

ColumnLayout {
    id: full

    property var m

    spacing: Kirigami.Units.largeSpacing
    Layout.preferredWidth: Kirigami.Units.gridUnit * 20
    Layout.minimumWidth: Kirigami.Units.gridUnit * 17

    BatteryCard {
        m: full.m
        Layout.fillWidth: true
    }

    Rectangle {
        Layout.fillWidth: true
        Layout.preferredHeight: 1
        color: Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g,
                       Kirigami.Theme.textColor.b, 0.12)
    }

    Details {
        m: full.m
        Layout.fillWidth: true
    }
}
