import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Inline status line with a macOS-style circular progress ring, tabular %,
// pre-download large-file confirmation (>300 MB), and one-click Retry button.
RowLayout {
  id: root

  property bool busy: false
  property real progressValue: 0
  property int progressPct: 0
  property bool progressIndeterminate: false
  property string statusMessage: ""
  property string errorMessage: ""
  property bool canRetry: false
  property bool confirmLarge: false
  property string confirmLargeSize: ""
  property string retryLabel: "Retry"
  property string downloadLabel: "Download"
  property string cancelLabel: "Cancel"

  signal retryClicked()
  signal confirmDownloadClicked()
  signal cancelConfirmClicked()

  visible: errorMessage !== "" || statusMessage !== "" || confirmLarge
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
    text: root.confirmLarge
      ? ("Large clip (~" + root.confirmLargeSize + "). Download anyway?")
      : (root.errorMessage !== "" ? root.errorMessage : root.statusMessage)
    color: (root.errorMessage !== "" || root.confirmLarge) ? Commons.Color.urgent : Commons.Color.popups.text
    opacity: (root.errorMessage !== "" || root.confirmLarge) ? 1.0 : 0.85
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

  Button {
    visible: !root.busy && root.errorMessage !== "" && root.canRetry && !root.confirmLarge
    text: root.retryLabel
    bordered: true
    selected: true
    onClicked: root.retryClicked()
  }

  Button {
    visible: root.confirmLarge && !root.busy
    text: root.downloadLabel
    bordered: true
    selected: true
    onClicked: root.confirmDownloadClicked()
  }

  Button {
    visible: root.confirmLarge && !root.busy
    text: root.cancelLabel
    bordered: true
    onClicked: root.cancelConfirmClicked()
  }
}
