import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons

// Inline status line with a macOS-style circular progress ring and tabular %.
RowLayout {
  id: root

  property bool busy: false
  property real progressValue: 0
  property int progressPct: 0
  property bool progressIndeterminate: false
  property string statusMessage: ""
  property string errorMessage: ""

  visible: errorMessage !== "" || statusMessage !== ""
  spacing: Style.space(8)

  CircularProgress {
    visible: root.busy
    Layout.preferredWidth: Style.space(18)
    Layout.preferredHeight: Style.space(18)
    value: root.progressValue
    indeterminate: root.progressIndeterminate
    lineWidth: 2.2
  }

  Text {
    Layout.fillWidth: true
    textFormat: Text.PlainText
    wrapMode: Text.Wrap
    text: root.errorMessage !== "" ? root.errorMessage : root.statusMessage
    color: root.errorMessage !== "" ? Commons.Color.urgent : Commons.Color.popups.text
    opacity: root.errorMessage !== "" ? 1.0 : 0.85
    font.family: Style.font.family
    font.pixelSize: Style.font.caption
    font.features: ({ "tnum": 1 })
  }

  Text {
    visible: root.busy && !root.progressIndeterminate && root.progressPct > 0
    textFormat: Text.PlainText
    text: root.progressPct + "%"
    color: Commons.Color.accent
    font.family: Style.font.family
    font.pixelSize: Style.font.caption
    font.bold: true
    font.features: ({ "tnum": 1 })
  }
}
