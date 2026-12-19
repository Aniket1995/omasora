import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Rectangle {
    id: tile

    required property var itemData
    readonly property bool isSelected: backend.selectedItem && backend.selectedItem.id === itemData.id
    readonly property bool isActive: itemData.isLocal === true && itemData.path === backend.activeVideoPath
    readonly property bool isDownloaded: itemData.isLocal === true || itemData.downloaded === true

    color: isSelected
        ? (theme.colors.selection || Qt.rgba(1, 1, 1, 0.12))
        : (hoverHandler.hovered ? Qt.rgba(1, 1, 1, 0.06) : (theme.colors.lighter_background || "transparent"))
    radius: theme.radius
    border.color: isSelected ? theme.accent : theme.colors.selection
    border.width: isSelected ? 2 : 1

    HoverHandler { id: hoverHandler }

    MouseArea {
        anchors.fill: parent
        onClicked: backend.selectItem(tile.itemData)
        onDoubleClicked: {
            backend.selectItem(tile.itemData)
            backend.trySelected()
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 8
        spacing: 6

        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: Math.max(2, Math.min(8, theme.radius))
            color: "#151820"
            clip: true

            Image {
                anchors.fill: parent
                source: tile.itemData.thumbUrl || ""
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: true
            }

            Label {
                anchors.centerIn: parent
                visible: !tile.itemData.thumbUrl || tile.itemData.thumbUrl === ""
                text: qsTr("Generating…")
                color: Qt.rgba(1, 1, 1, 0.6)
                font.pixelSize: 11
            }

            // Active / Cached badge
            Rectangle {
                visible: tile.isActive || (!tile.itemData.isLocal && tile.isDownloaded)
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.margins: 6
                radius: 4
                color: tile.isActive ? theme.accent : Qt.rgba(0, 0, 0, 0.72)
                implicitWidth: pillLbl.implicitWidth + 10
                implicitHeight: 20

                Label {
                    id: pillLbl
                    anchors.centerIn: parent
                    text: tile.isActive ? qsTr("Active") : qsTr("Cached")
                    color: tile.isActive ? theme.accentForeground : "white"
                    font.pixelSize: 10
                    font.weight: Font.DemiBold
                }
            }

            // Duration badge
            Rectangle {
                visible: (tile.itemData.duration || "") !== ""
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: 6
                radius: 4
                color: Qt.rgba(0, 0, 0, 0.72)
                implicitWidth: durLbl.implicitWidth + 8
                implicitHeight: 18

                Label {
                    id: durLbl
                    anchors.centerIn: parent
                    text: tile.itemData.duration || ""
                    color: "white"
                    font.pixelSize: 10
                }
            }
        }

        Label {
            Layout.fillWidth: true
            text: tile.itemData.title || ""
            font.pixelSize: 13
            font.weight: Font.Medium
            elide: Text.ElideRight
        }

        Label {
            Layout.fillWidth: true
            text: tile.itemData.isLocal
                ? (tile.itemData.sizeText || "")
                : (tile.itemData.channel || qsTr("YouTube"))
            font.pixelSize: 11
            color: theme.foreground
            opacity: 0.65
            elide: Text.ElideRight
        }
    }
}
