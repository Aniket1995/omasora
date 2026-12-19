import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Popup {
    id: help

    property bool rightToLeft: false

    anchors.centerIn: Overlay.overlay
    modal: true
    focus: true
    padding: 24
    background: Rectangle {
        color: theme.background
        border.color: theme.colors.selection
        radius: theme.radius
    }

    ColumnLayout {
        spacing: 8
        LayoutMirroring.enabled: help.rightToLeft
        LayoutMirroring.childrenInherit: true

        Label {
            text: qsTr("Keyboard Shortcuts")
            font.pixelSize: 16
            font.weight: Font.DemiBold
            Layout.bottomMargin: 4
        }

        Repeater {
            model: [
                { keys: "/", action: qsTr("Focus search or paste YouTube URL") },
                { keys: "Tab", action: qsTr("Switch Library and Discover") },
                { keys: "Space", action: qsTr("Play or stop live preview") },
                { keys: "Enter", action: qsTr("Apply or download selected wallpaper") },
                { keys: "P", action: qsTr("Preview on MacOS lock screen") },
                { keys: "?", action: qsTr("Show or hide the shortcuts") },
                { keys: "Q", action: qsTr("Quit") }
            ]
            delegate: RowLayout {
                required property var modelData
                spacing: 24

                Label {
                    Layout.preferredWidth: 72
                    text: modelData.keys
                    color: theme.accent
                    font.bold: true
                }
                Label { text: modelData.action }
            }
        }
    }
}
