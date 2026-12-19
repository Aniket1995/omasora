import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

Rectangle {
    id: stage

    property bool showClockOverlay: true
    readonly property var item: backend.selectedItem
    readonly property bool hasItem: item && item.id !== undefined && item.id !== ""
    readonly property bool isLocal: hasItem && item.isLocal === true
    readonly property bool isDownloaded: isLocal || (hasItem && item.downloaded === true)
    readonly property bool isActive: isLocal && item.path === backend.activeVideoPath

    color: theme.colors.lighter_background || theme.background
    radius: theme.radius
    border.color: theme.colors.selection
    border.width: 1
    clip: true

    RowLayout {
        anchors.fill: parent
        anchors.margins: 16
        spacing: 20

        // 16:9 live preview stage with macOS clock overlay
        Rectangle {
            Layout.preferredWidth: Math.min(440, Math.round(stage.width * 0.48))
            Layout.fillHeight: true
            radius: Math.max(4, theme.radius)
            color: "#111318"
            clip: true

            Image {
                anchors.fill: parent
                source: stage.hasItem ? (stage.item.thumbUrl || "") : ""
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                visible: source.toString().length > 0
            }

            // Lazy-loaded QtMultimedia video preview so startup stays instant.
            Loader {
                id: videoLoader
                anchors.fill: parent
                active: backend.previewActive
                source: "VideoPreview.qml"
            }

            // Subtle dark scrim for macOS clock readability
            Rectangle {
                anchors.fill: parent
                visible: stage.hasItem && stage.showClockOverlay
                gradient: Gradient {
                    GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.36) }
                    GradientStop { position: 0.5; color: Qt.rgba(0, 0, 0, 0.04) }
                    GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.42) }
                }
            }

            // Simulated macOS lock screen clock preview
            Column {
                anchors.top: parent.top
                anchors.topMargin: 18
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: -4
                visible: stage.hasItem && stage.showClockOverlay

                Label {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: Qt.formatDate(new Date(), "ddd d MMM")
                    color: Qt.rgba(1, 1, 1, 0.92)
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                }
                Label {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: Qt.formatTime(new Date(), "HH:mm")
                    color: Qt.rgba(1, 1, 1, 0.85)
                    font.pixelSize: 44
                    font.weight: Font.Bold
                }
            }

            // Status pill in preview corner
            Rectangle {
                visible: backend.resolvingPreview || backend.previewActive
                anchors.left: parent.left
                anchors.bottom: parent.bottom
                anchors.margins: 10
                width: badgeLabel.implicitWidth + 16
                height: 24
                radius: 12
                color: Qt.rgba(0, 0, 0, 0.65)

                Label {
                    id: badgeLabel
                    anchors.centerIn: parent
                    text: backend.resolvingPreview ? qsTr("Buffering stream…") : qsTr("Live preview")
                    color: "white"
                    font.pixelSize: 11
                }
            }

            // Empty placeholder
            Label {
                anchors.centerIn: parent
                visible: !stage.hasItem
                text: qsTr("Select a wallpaper below")
                color: Qt.rgba(1, 1, 1, 0.6)
            }
        }

        // Right detail & action controls
        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 10

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Label {
                    Layout.fillWidth: true
                    text: stage.hasItem ? (stage.item.title || "") : qsTr("No wallpaper selected")
                    font.pixelSize: 20
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }

                Rectangle {
                    visible: stage.isActive
                    color: theme.accent
                    radius: Math.max(4, Math.min(12, theme.radius))
                    implicitWidth: activeLbl.implicitWidth + 14
                    implicitHeight: 24
                    Label {
                        id: activeLbl
                        anchors.centerIn: parent
                        text: qsTr("Active")
                        color: theme.accentForeground
                        font.pixelSize: 11
                        font.weight: Font.DemiBold
                    }
                }
            }

            Label {
                Layout.fillWidth: true
                visible: stage.hasItem
                text: stage.isLocal
                    ? [stage.item.duration, stage.item.sizeText, stage.item.fileName].filter(Boolean).join("  ·  ")
                    : [stage.item.channel, stage.item.duration].filter(Boolean).join("  ·  ")
                color: theme.foreground
                opacity: 0.7
                elide: Text.ElideRight
            }

            CheckBox {
                id: clockToggle
                text: qsTr("Show macOS clock overlay")
                checked: stage.showClockOverlay
                focusPolicy: Qt.NoFocus
                onToggled: stage.showClockOverlay = checked
            }

            // Progress bar while downloading/converting
            ColumnLayout {
                Layout.fillWidth: true
                visible: backend.downloading
                spacing: 4

                ProgressBar {
                    Layout.fillWidth: true
                    value: backend.downloadProgress
                    Material.accent: theme.accent
                }

                RowLayout {
                    Layout.fillWidth: true
                    Label {
                        Layout.fillWidth: true
                        text: backend.statusMessage
                        font.pixelSize: 12
                        color: theme.foreground
                        opacity: 0.75
                    }
                    Button {
                        text: qsTr("Cancel")
                        flat: true
                        focusPolicy: Qt.NoFocus
                        Material.roundedScale: theme.radius
                        onClicked: backend.cancelWork()
                    }
                }
            }

            Item { Layout.fillHeight: true }

            // Primary action buttons
            Flow {
                Layout.fillWidth: true
                spacing: 8
                visible: stage.hasItem

                Button {
                    id: tryButton
                    text: backend.previewActive ? qsTr("Stop Preview") : (stage.isDownloaded ? qsTr("Play Preview") : qsTr("Try Stream"))
                    focusPolicy: Qt.NoFocus
                    Material.roundedScale: theme.radius
                    enabled: !backend.resolvingPreview
                    onClicked: backend.previewActive ? backend.stopPreview() : backend.trySelected()
                }

                Button {
                    id: applyButton
                    text: stage.isDownloaded
                        ? (stage.isActive ? qsTr("Re-apply") : qsTr("Set Lock Wallpaper"))
                        : qsTr("Download & Apply")
                    highlighted: true
                    focusPolicy: Qt.NoFocus
                    Material.roundedScale: theme.radius
                    enabled: !backend.downloading
                    onClicked: backend.applySelected()
                    contentItem: Label {
                        text: applyButton.text
                        font: applyButton.font
                        color: theme.accentForeground
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }
                }

                Button {
                    visible: !stage.isDownloaded
                    text: qsTr("Save to Library")
                    focusPolicy: Qt.NoFocus
                    Material.roundedScale: theme.radius
                    enabled: !backend.downloading
                    onClicked: backend.downloadSelected(false)
                }

                Button {
                    visible: stage.isLocal
                    text: qsTr("Lock Preview")
                    focusPolicy: Qt.NoFocus
                    Material.roundedScale: theme.radius
                    onClicked: backend.previewOnLockScreen()
                }

                Button {
                    visible: stage.isLocal && stage.item.removable === true
                    text: qsTr("Delete")
                    flat: true
                    focusPolicy: Qt.NoFocus
                    Material.roundedScale: theme.radius
                    onClicked: backend.deleteSelected()
                }
            }
        }
    }
}
