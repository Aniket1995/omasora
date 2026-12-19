import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

ApplicationWindow {
    id: win
    width: 1120
    height: 780
    minimumWidth: 760
    minimumHeight: 560
    visible: true
    title: "Wallreel"
    color: theme.background

    Material.theme: theme.light ? Material.Light : Material.Dark
    Material.accent: theme.accent
    Material.background: theme.background
    Material.foreground: theme.foreground

    readonly property bool rightToLeft: Qt.application.layoutDirection === Qt.RightToLeft
    readonly property bool typing: searchField.activeFocus || help.opened

    Shortcut { sequence: "/"; enabled: !searchField.activeFocus && !help.opened; onActivated: searchField.forceActiveFocus() }
    Shortcut { sequence: "Tab"; enabled: !win.typing; onActivated: backend.tabIndex = backend.tabIndex === 0 ? 1 : 0 }
    Shortcut { sequence: "Space"; enabled: !win.typing; onActivated: backend.previewActive ? backend.stopPreview() : backend.trySelected() }
    Shortcut { sequence: "Return"; enabled: !win.typing; onActivated: backend.applySelected() }
    Shortcut { sequence: "P"; enabled: !win.typing; onActivated: backend.previewOnLockScreen() }
    Shortcut { sequence: "?"; enabled: !searchField.activeFocus; onActivated: help.opened ? help.close() : help.open() }
    Shortcut { sequence: "Q"; enabled: !win.typing; onActivated: Qt.quit() }
    Shortcut { sequence: "Ctrl+Q"; onActivated: Qt.quit() }
    Shortcut {
        sequence: "Escape"
        enabled: !help.opened
        onActivated: {
            if (searchField.activeFocus)
                win.contentItem.forceActiveFocus()
            else if (backend.previewActive)
                backend.stopPreview()
        }
    }

    Item {
        anchors.fill: parent
        LayoutMirroring.enabled: win.rightToLeft
        LayoutMirroring.childrenInherit: true

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 18
            spacing: 14

            // Top bar: tabs, YouTube search/URL input, help
            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                Button {
                    id: libTab
                    objectName: "libraryTab"
                    text: qsTr("Library (%1)").arg(backend.localCount)
                    highlighted: backend.tabIndex === 0
                    focusPolicy: Qt.NoFocus
                    Material.roundedScale: theme.radius
                    onClicked: backend.tabIndex = 0
                    contentItem: Label {
                        text: libTab.text
                        font: libTab.font
                        color: libTab.highlighted ? theme.accentForeground : theme.foreground
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }
                }

                Button {
                    id: discoverTab
                    objectName: "discoverTab"
                    text: qsTr("Discover")
                    highlighted: backend.tabIndex === 1
                    focusPolicy: Qt.NoFocus
                    Material.roundedScale: theme.radius
                    onClicked: backend.tabIndex = 1
                    contentItem: Label {
                        text: discoverTab.text
                        font: discoverTab.font
                        color: discoverTab.highlighted ? theme.accentForeground : theme.foreground
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }
                }

                TextField {
                    id: searchField
                    objectName: "searchField"
                    Layout.fillWidth: true
                    placeholderText: qsTr("Search YouTube aerials or paste a YouTube link…")
                    text: backend.searchQuery
                    selectByMouse: true
                    Material.roundedScale: theme.radius
                    onTextChanged: if (backend.tabIndex === 0) backend.searchQuery = text
                    onAccepted: {
                        backend.search(text)
                        win.contentItem.forceActiveFocus()
                    }
                }

                Button {
                    id: searchButton
                    objectName: "searchButton"
                    text: backend.searching ? qsTr("Searching…") : qsTr("Search")
                    enabled: !backend.searching && searchField.text.trim().length > 0
                    focusPolicy: Qt.NoFocus
                    Material.roundedScale: theme.radius
                    onClicked: {
                        backend.search(searchField.text)
                        win.contentItem.forceActiveFocus()
                    }
                }

                Button {
                    text: "?"
                    flat: true
                    focusPolicy: Qt.NoFocus
                    Material.roundedScale: theme.radius
                    onClicked: help.open()
                }
            }

            // macOS-inspired aerial preset search chips
            Flow {
                Layout.fillWidth: true
                spacing: 6

                Repeater {
                    model: [
                        qsTr("4K aerial mountains"),
                        qsTr("4K ocean coast"),
                        qsTr("4K snow forest"),
                        qsTr("4K earth from space"),
                        qsTr("4K night city drone")
                    ]
                    delegate: Button {
                        required property string modelData
                        text: modelData
                        flat: true
                        focusPolicy: Qt.NoFocus
                        Material.roundedScale: theme.radius
                        font.pixelSize: 12
                        onClicked: {
                            searchField.text = modelData
                            backend.search(modelData)
                        }
                    }
                }
            }

            // Top preview stage
            PreviewStage {
                objectName: "previewStage"
                Layout.fillWidth: true
                Layout.preferredHeight: 260
            }

            // Thumbnail grid (Library or Search results)
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true

                GridView {
                    id: grid
                    objectName: "wallGrid"
                    anchors.fill: parent
                    clip: true
                    readonly property int columns: Math.max(2, Math.floor(width / 240))
                    cellWidth: Math.floor(width / columns)
                    cellHeight: Math.round(cellWidth * 0.72) + 46
                    model: backend.tabIndex === 0 ? backend.localItems : backend.searchResults

                    delegate: Item {
                        required property var modelData
                        width: grid.cellWidth
                        height: grid.cellHeight

                        WallTile {
                            anchors.fill: parent
                            anchors.margins: 6
                            itemData: modelData
                        }
                    }
                }

                Label {
                    anchors.centerIn: parent
                    visible: grid.count === 0 && !backend.searching
                    text: backend.tabIndex === 0
                        ? qsTr("No downloaded wallpapers yet. Use Discover or paste a YouTube link above.")
                        : qsTr("Search above or click an aerial preset to browse YouTube wallpapers.")
                    color: theme.foreground
                    opacity: 0.65
                    wrapMode: Text.Wrap
                    horizontalAlignment: Text.AlignHCenter
                    width: Math.min(parent.width - 48, 420)
                }

                BusyIndicator {
                    anchors.centerIn: parent
                    running: backend.searching
                    visible: backend.searching
                }
            }

            // Bottom status bar
            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                Label {
                    Layout.fillWidth: true
                    text: backend.errorMessage !== "" ? backend.errorMessage : backend.statusMessage
                    color: backend.errorMessage !== ""
                        ? (theme.colors.red || "#ff6b6b")
                        : theme.foreground
                    opacity: backend.errorMessage !== "" ? 1.0 : 0.7
                    elide: Text.ElideRight
                    font.pixelSize: 12
                }

                Button {
                    text: qsTr("Use Static Wallpaper")
                    flat: true
                    visible: backend.activeVideoPath !== ""
                    focusPolicy: Qt.NoFocus
                    Material.roundedScale: theme.radius
                    onClicked: backend.clearLockVideo()
                }
            }
        }
    }

    HelpPopup {
        id: help
        objectName: "help"
        rightToLeft: win.rightToLeft
    }
}
