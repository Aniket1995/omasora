import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Scrollable saved wallpapers list with smooth top/bottom gradient fade masks
// so rows dissolve gently instead of chopping harshly at the viewport edge.
Item {
  id: root

  property var videos: []
  property bool busy: false
  property string confirmDeleteFile: ""
  property string deleteConfirmText: "Confirm"

  signal hoveredChanged(var item, bool isHovered)
  signal applyRequested(string fileName)
  signal deleteRequested(string fileName)

  visible: videos.length > 0
  height: Math.min(Style.space(220), videosCol.implicitHeight)

  Flickable {
    id: listFlick
    anchors.fill: parent
    contentWidth: width
    contentHeight: videosCol.implicitHeight
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    interactive: contentHeight > height

    Column {
      id: videosCol
      width: parent.width
      spacing: Style.space(4)

      Repeater {
        model: root.videos
        delegate: RowLayout {
          required property var modelData
          width: videosCol.width
          spacing: Style.space(6)

          Rectangle {
            Layout.preferredWidth: Style.space(48)
            Layout.preferredHeight: Style.space(27)
            radius: Math.min(4, Style.cornerRadius)
            color: "#151820"
            clip: true

            Image {
              anchors.fill: parent
              source: String(modelData.thumbUrl || "")
              fillMode: Image.PreserveAspectCrop
              asynchronous: true
              cache: true
            }
          }

          Button {
            Layout.fillWidth: true
            leftAlign: true
            text: String(modelData.title || modelData.fileName || "").replace(/[<>]/g, "").trim()
            selected: modelData.active === true
            bordered: modelData.active === true
            enabled: !root.busy
            onHovered: function(isHovered) { root.hoveredChanged(modelData, isHovered) }
            onClicked: root.applyRequested(String(modelData.fileName || ""))
          }

          Text {
            textFormat: Text.PlainText
            text: String(modelData.sizeText || "")
            color: Commons.Color.popups.text
            opacity: 0.6
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
          }

          Button {
            visible: modelData.removable === true
            text: root.confirmDeleteFile === modelData.fileName ? root.deleteConfirmText : "×"
            bordered: root.confirmDeleteFile === modelData.fileName
            enabled: !root.busy
            onClicked: root.deleteRequested(String(modelData.fileName || ""))
          }
        }
      }
    }
  }

  // Smooth top fade overlay when scrolled down.
  Rectangle {
    anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
    height: Style.space(22)
    opacity: listFlick.contentY > 2 ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic } }
    gradient: Gradient {
      GradientStop { position: 0.0; color: Commons.Color.popups.background }
      GradientStop { position: 1.0; color: Qt.rgba(Commons.Color.popups.background.r, Commons.Color.popups.background.g, Commons.Color.popups.background.b, 0) }
    }
  }

  // Smooth bottom fade overlay so trailing rows fade out gracefully.
  Rectangle {
    anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
    height: Style.space(34)
    opacity: listFlick.contentHeight > listFlick.height && (listFlick.contentY + listFlick.height) < listFlick.contentHeight - 2 ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic } }
    gradient: Gradient {
      GradientStop { position: 0.0; color: Qt.rgba(Commons.Color.popups.background.r, Commons.Color.popups.background.g, Commons.Color.popups.background.b, 0) }
      GradientStop { position: 1.0; color: Commons.Color.popups.background }
    }
  }
}
