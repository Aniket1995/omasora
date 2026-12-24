import QtQuick
import QtQuick.Layouts
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

Panel {
  id: root
  moduleName: "io.github.aniket1995.wallreel"
  ipcTarget: "io.github.aniket1995.wallreel"
  manageIpc: false

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  readonly property string cliPath: Qt.resolvedUrl("bin/wallreel").toString().replace(/^file:\/\//, "")

  property string activeVideo: ""
  property string lockDesign: ""
  property bool lockExplorerInstalled: true
  property bool macosDesignInstalled: false
  property bool smoothUnlock: true
  property var videos: []
  property var hoveredVideo: null
  property bool busy: false
  property real progressValue: 0
  property int progressPct: 0
  property bool progressIndeterminate: false
  property string statusMessage: ""
  property string errorMessage: ""
  property var lastFailedArgs: []
  property var currentArgs: []
  property string confirmLargeUrl: ""
  property string confirmLargeSize: ""
  property string confirmDeleteFile: ""
  property string pendingStatusKey: ""

  readonly property var previewVideo: {
    if (root.hoveredVideo) return root.hoveredVideo
    for (let i = 0; i < root.videos.length; i++) {
      if (root.videos[i].active === true) return root.videos[i]
    }
    return root.videos.length > 0 ? root.videos[0] : null
  }

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  function safeText(value) {
    return String(value === undefined || value === null ? "" : value).replace(/[<>]/g, "").trim()
  }

  function activeVideoName() {
    if (!root.activeVideo) return ""
    for (let i = 0; i < root.videos.length; i++) {
      if (root.videos[i].path === root.activeVideo) return root.videos[i].title || root.videos[i].fileName
    }
    const parts = root.activeVideo.split("/")
    return parts.length > 0 ? parts[parts.length - 1] : root.activeVideo
  }

  function refreshStatus() {
    if (!statusProc.running) statusProc.running = true
  }

  function runCli(args, statusKey) {
    if (root.busy) return
    root.errorMessage = ""
    root.confirmDeleteFile = ""
    root.confirmLargeUrl = ""
    root.confirmLargeSize = ""
    root.currentArgs = args.slice()
    root.pendingStatusKey = statusKey || ""
    root.statusMessage = statusKey ? strings.t(statusKey) : ""
    root.progressValue = 0
    root.progressPct = 0
    root.progressIndeterminate = true
    root.busy = true
    workProc.command = [root.cliPath].concat(args)
    workProc.running = true
  }

  function submitUrl() {
    const content = panel.loadedContent
    const url = content && content.urlField ? content.urlField.text.trim() : ""
    if (!url || root.busy) return
    runCli(["set", url], "status.fetching")
  }

  function cancelWork() {
    if (!workProc.running) return
    workProc.signal(15)
    root.busy = false
    root.errorMessage = ""
    root.statusMessage = strings.t("status.cancelled")
  }

  onOpenedChanged: {
    if (opened) {
      root.confirmDeleteFile = ""
      root.hoveredVideo = null
      refreshStatus()
    }
  }

  Timer {
    id: confirmResetTimer
    interval: 4000
    onTriggered: root.confirmDeleteFile = ""
  }

  Process {
    id: statusProc
    command: [root.cliPath, "status", "--json"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try {
          const data = JSON.parse(text || "{}")
          root.activeVideo = String(data.activeVideo || "")
          root.lockDesign = String(data.design || "")
          root.lockExplorerInstalled = data.lockExplorerInstalled === true
          root.macosDesignInstalled = data.macosDesignInstalled === true
          root.smoothUnlock = data.smoothUnlock !== false
          root.videos = Array.isArray(data.videos) ? data.videos : []
        } catch (e) {}
      }
    }
  }

  Process {
    id: workProc
    property string lastErr: ""
    stdout: SplitParser {
      onRead: function(line) {
        const trimmed = String(line || "").trim()
        if (trimmed.indexOf("CONFIRM_LARGE ") === 0) {
          const m = trimmed.match(/^CONFIRM_LARGE\s+([0-9.]+\s+[A-Za-z]+)\s+(\S+)$/)
          if (m) {
            root.confirmLargeSize = m[1]
            root.confirmLargeUrl = m[2]
          }
          return
        }
        if (trimmed.indexOf("PROGRESS ") === 0) {
          const parts = trimmed.split(" ")
          const pct = parts.length > 1 ? (Number(parts[1]) || 0) : 0
          const stage = parts.length > 2 ? parts[2] : ""
          if (stage === "fetching_info") { root.progressIndeterminate = true; root.statusMessage = strings.t("status.fetching") }
          else if (stage === "clipping") { root.progressIndeterminate = true; root.statusMessage = strings.t("status.clipping") }
          else if (stage === "downloading") {
            const clamped = Math.max(root.progressPct, Math.min(100, Math.round(pct)))
            root.progressIndeterminate = false; root.progressPct = clamped; root.progressValue = clamped / 100.0
            root.statusMessage = strings.t("status.downloading")
          } else if (stage === "optimizing") {
            root.progressIndeterminate = false; root.progressPct = Math.max(root.progressPct, 92); root.progressValue = root.progressPct / 100.0
            root.statusMessage = strings.t("status.optimizing")
          } else if (stage === "applying" || stage === "cached") {
            root.progressIndeterminate = false; root.progressPct = 100; root.progressValue = 1.0
            root.statusMessage = strings.t("status.applying")
          }
        }
      }
    }
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: workProc.lastErr = String(text || "").trim()
    }
    onExited: function(exitCode) {
      root.busy = false
      root.progressIndeterminate = false
      root.progressPct = 0
      root.progressValue = 0
      if (exitCode === 3 && root.confirmLargeUrl !== "") {
        root.errorMessage = ""
        root.statusMessage = ""
        workProc.lastErr = ""
        root.pendingStatusKey = ""
        return
      }
      if (exitCode !== 0) {
        root.errorMessage = root.safeText(workProc.lastErr || "Command failed").replace(/^wallreel:\s*/, "")
        root.lastFailedArgs = root.currentArgs.length > 0 && root.currentArgs[0] === "set" ? root.currentArgs.slice() : []
        root.statusMessage = ""
      } else {
        root.errorMessage = ""
        root.lastFailedArgs = []
        if (root.pendingStatusKey) root.statusMessage = strings.t(root.pendingStatusKey)
        if (panel.loadedContent && panel.loadedContent.urlField) panel.loadedContent.urlField.text = ""
      }
      workProc.lastErr = ""
      root.pendingStatusKey = ""
      root.refreshStatus()
    }
  }

  ShellIpc {
    target: root.ipcTarget
    function open(): void { root.open() }
    function close(): void { root.close() }
    function show(): void { root.open() }
    function hide(): void { root.close() }
    function toggle(): void { root.toggle() }
    function setUrl(url: string): string {
      if (!url || root.busy) return "busy-or-empty"
      root.runCli(["set", url], "status.fetching")
      return "ok"
    }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    active: root.busy
    iconComponent: Component {
      SoraIcon {
        looping: root.busy
        error: root.errorMessage !== "" && !root.busy
        ink: button.foreground
        accent: Commons.Color.accent
        errorColor: Commons.Color.urgent
      }
    }
    tooltipText: root.activeVideo !== ""
      ? strings.t("tooltip.active").arg(root.safeText(root.activeVideoName()))
      : strings.t("tooltip.idle")

    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) {
        if (root.activeVideo !== "") root.runCli(["clear"], "status.cleared")
        else root.refreshStatus()
      } else {
        root.toggle()
      }
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent ? panel.loadedContent.urlField : null
    contentWidth: panel.fittedContentWidth(Style.space(420))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight, Style.space(680))

    content: PanelKeyCatcher {
      id: keyCatcher
      property alias urlField: urlField
      blocked: urlField.activeFocus
      implicitHeight: col.implicitHeight
      anchors.fill: parent
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }

      Column {
        id: col
        width: parent.width
        spacing: Style.space(10)

        PanelHero {
          id: hero
          width: parent.width
          title: strings.t("panel.title")
          meta: root.activeVideo !== "" ? strings.t("panel.subtitle.active").arg(root.activeVideoName()) : strings.t("panel.subtitle.static")
          detail: root.lockDesign === "my-omasora" ? "Oma-Sora" : root.lockDesign
          iconComponent: Component {
            SoraIcon {
              id: headerIcon
              width: Style.space(34); height: Style.space(34)
              looping: root.busy
              error: root.errorMessage !== "" && !root.busy
              ink: Commons.Color.popups.text
              accent: Commons.Color.accent
              errorColor: Commons.Color.urgent
              Component.onCompleted: if (root.opened) Qt.callLater(playOnce)
              Connections {
                target: root
                function onOpenedChanged() { if (root.opened) headerIcon.playOnce() }
              }
            }
          }
        }

        // Thumbnail preview card matching wallpaper aspect ratio (16:9 default)
        BorderSurface {
          visible: root.previewVideo !== null
          width: parent.width
          height: {
            const ratio = previewImg.status === Image.Ready && previewImg.implicitWidth > 0 && previewImg.implicitHeight > 0
              ? (previewImg.implicitHeight / previewImg.implicitWidth)
              : (9.0 / 16.0)
            return Math.min(Style.space(260), Math.max(Style.space(120), Math.round(width * ratio)))
          }
          radius: Style.cornerRadius
          color: "#111318"
          borderSpec: Border.controlSpec("normal", Commons.Color.popups.text, Commons.Color.accent)
          clip: true

          Image {
            id: previewImg
            anchors.fill: parent
            source: root.previewVideo ? String(root.previewVideo.thumbUrl || "") : ""
            fillMode: Image.PreserveAspectFit
            asynchronous: true
            cache: true
          }

          Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: previewMetaRow.implicitHeight + Style.space(14)
            gradient: Gradient {
              GradientStop { position: 0.0; color: "transparent" }
              GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.82) }
            }

            RowLayout {
              id: previewMetaRow
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.bottom: parent.bottom
              anchors.margins: Style.space(8)
              spacing: Style.space(8)

              Text {
                Layout.fillWidth: true
                textFormat: Text.PlainText
                text: root.previewVideo ? String(root.previewVideo.title || root.previewVideo.fileName || "") : ""
                color: "white"
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
                font.bold: true
                elide: Text.ElideRight
              }

              Text {
                textFormat: Text.PlainText
                text: root.previewVideo ? String(root.previewVideo.sizeText || "") : ""
                color: Qt.rgba(1, 1, 1, 0.78)
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
              }
            }
          }
        }

        // Paste YouTube URL row
        RowLayout {
          width: parent.width
          spacing: Style.space(6)

          TextField {
            id: urlField
            Layout.fillWidth: true
            placeholderText: strings.t("panel.urlPlaceholder")
            enabled: !root.busy
            onAccepted: root.submitUrl()
            Keys.onEscapePressed: root.close()
          }

          Button {
            text: root.busy ? strings.t("panel.cancel") : strings.t("panel.apply")
            bordered: true
            selected: !root.busy && urlField.text.trim().length > 0
            onClicked: root.busy ? root.cancelWork() : root.submitUrl()
          }
        }

        DownloadStatusRow {
          width: parent.width
          busy: root.busy
          progressValue: root.progressValue
          progressPct: root.progressPct
          progressIndeterminate: root.progressIndeterminate
          statusMessage: root.statusMessage
          errorMessage: root.errorMessage
          canRetry: root.lastFailedArgs.length > 0
          confirmLarge: root.confirmLargeUrl !== ""
          confirmLargeSize: root.confirmLargeSize
          onRetryClicked: root.runCli(root.lastFailedArgs, "status.fetching")
          onConfirmDownloadClicked: {
            const url = root.confirmLargeUrl
            root.runCli(["set", url, "--confirm-large"], "status.fetching")
          }
          onCancelConfirmClicked: {
            root.confirmLargeUrl = ""
            root.confirmLargeSize = ""
            root.statusMessage = strings.t("status.cancelled")
          }
        }

        // Lock Explorer prerequisite hint
        Text {
          visible: !root.lockExplorerInstalled
          width: parent.width
          textFormat: Text.PlainText
          wrapMode: Text.Wrap
          text: strings.t("panel.hint.lockExplorer")
          color: Commons.Color.urgent
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
        }

        PanelSectionHeader {
          width: parent.width
          text: strings.t("panel.saved")
        }

        Text {
          visible: root.videos.length === 0
          width: parent.width
          textFormat: Text.PlainText
          wrapMode: Text.Wrap
          text: strings.t("panel.empty")
          color: Commons.Color.popups.text
          opacity: 0.65
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
        }

        WallpaperList {
          width: parent.width
          videos: root.videos
          busy: root.busy
          confirmDeleteFile: root.confirmDeleteFile
          deleteConfirmText: strings.t("panel.deleteConfirm")
          onHoveredChanged: function(item, isHovered) {
            root.hoveredVideo = isHovered ? item : (root.hoveredVideo === item ? null : root.hoveredVideo)
          }
          onApplyRequested: function(fileName) { root.runCli(["apply", fileName], "status.applied") }
          onDeleteRequested: function(fname) {
            if (root.confirmDeleteFile !== fname) {
              root.confirmDeleteFile = fname
              confirmResetTimer.restart()
            } else {
              confirmResetTimer.stop()
              root.confirmDeleteFile = ""
              root.runCli(["delete", fname], "status.deleted")
            }
          }
        }

        // Smooth unlock toggle (enabled by default; opt-out returns instant unlock).
        RowLayout {
          width: parent.width; spacing: Style.space(8)
          Text {
            Layout.fillWidth: true; textFormat: Text.PlainText
            text: "Smooth unlock (match final frame)"
            color: Commons.Color.popups.text; opacity: 0.78
            font.family: Style.font.family; font.pixelSize: Style.font.caption
          }
          ToggleSwitch {
            checked: root.smoothUnlock; enabled: !root.busy
            foreground: Commons.Color.popups.text; accent: Commons.Color.accent
            onToggled: { const next = !root.smoothUnlock; root.smoothUnlock = next; root.runCli(["set-smooth-unlock", next ? "on" : "off"], "") }
          }
        }

        // Bottom actions
        Flow {
          width: parent.width
          spacing: Style.space(6)

          Button {
            visible: root.activeVideo !== ""
            text: strings.t("panel.static")
            bordered: true
            enabled: !root.busy
            onClicked: root.runCli(["clear"], "status.cleared")
          }

          Button {
            visible: root.lockExplorerInstalled
            text: strings.t("panel.preview")
            bordered: true
            enabled: !root.busy
            onClicked: root.runCli(["preview"], "")
          }

          Button {
            visible: !root.macosDesignInstalled
            text: strings.t("panel.installDesign")
            bordered: true
            enabled: !root.busy
            onClicked: root.runCli(["install-design"], "status.designInstalled")
          }
        }
      }
    }
  }
}
