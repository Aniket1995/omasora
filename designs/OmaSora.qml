import QtQuick
import QtQuick.Effects
import QtMultimedia
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import "../plugins/io.github.sirjul1337.lock-explorer/designs"

// Oma-Sora lock screen: smooth macOS-style video fade-in on lock, gentle
// playbackRate deceleration + chrome fade-out on unlock, GPU grabToImage()
// frame handoff with automatic fast-JPEG ffmpeg fallback so the desktop
// wallpaper matches the exact final frame with zero visible snap or flash.
DesignBase {
  id: lock
  mediaStripAtBottom: true

  property bool promptOpen: false
  readonly property bool showPrompt: !lock.unlockPlayback && (promptOpen || lock.passwordText.length > 0 || lock.errorState || lock.authenticatingPassword)

  inputItem: showPrompt ? field.input : gate
  onShowPromptChanged: Qt.callLater(lock.forcePasswordFocus)

  readonly property string uiFont: "Adwaita Sans"
  readonly property int clockSize: Math.round(Style.font.baseSize * 10)
  readonly property int dateSize: Math.round(Style.font.baseSize * 1.65)
  readonly property bool hasVideoBg: lock.videoUrl.length > 0
  readonly property bool mapped: visible && Window.window !== null && Window.window.visible
  readonly property bool videoReady: playerLoader.item ? playerLoader.item.ready : false
  readonly property bool videoShowing: playerLoader.item ? playerLoader.item.showing : false
  readonly property string wallreelCli: Quickshell.env("HOME") + "/.config/omarchy/plugins/io.github.aniket1995.wallreel/bin/wallreel"
  readonly property string grabDir: Quickshell.env("HOME") + "/.local/state/omarchy/mac-lock-frames"

  property bool videoFailed: false
  property int lastPosMs: 0
  property real scrimDim: lock.showPrompt ? 0.36 : 0.0
  property bool unlockInFlight: false
  property bool unlockDoneEmitted: false
  property bool smoothUnlockEnabled: true

  FileView {
    id: settingsFile
    path: Quickshell.env("HOME") + "/.local/state/omarchy/wallreel-settings.json"
    watchChanges: true
    onFileChanged: reload()
    onLoaded: {
      try {
        var data = JSON.parse(text() || "{}")
        lock.smoothUnlockEnabled = data.smoothUnlock !== false
      } catch (e) {
        lock.smoothUnlockEnabled = true
      }
    }
  }

  // Hold the lock surface briefly during unlock so the video decelerates
  // smoothly and the exact final frame is applied underneath before release.
  handlesUnlock: true

  Behavior on scrimDim { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }

  function localVideoPath() {
    var u = String(lock.videoUrl || "")
    return u.indexOf("file://") === 0 ? decodeURIComponent(u.slice(7)) : ""
  }

  function finishUnlock() {
    if (unlockDoneEmitted) return
    unlockDoneEmitted = true
    unlockFailsafe.stop()
    decelTimer.stop()
    if (playerLoader.item) playerLoader.item.pauseNow()
    lock.unlockFinished()
  }

  function runFallbackCapture(vpath, posMs) {
    applyProc.command = [lock.wallreelCli, "capture-frame", vpath, String(posMs)]
    applyProc.running = true
  }

  function commitCurrentFrame() {
    var vpath = lock.localVideoPath()
    var posMs = lock.lastPosMs
    var pItem = playerLoader.item
    if (!vpath || !pItem || !pItem.outItem) { finishUnlock(); return }

    // Option 1: instant GPU grabToImage() (~20-40ms, pixel-accurate).
    pItem.pauseNow()
    var grabbed = pItem.outItem.grabToImage(function(result) {
      if (!lock.unlockInFlight || lock.unlockDoneEmitted) return
      var tmpPath = lock.grabDir + "/.grab-" + Date.now() + ".png"
      if (result && result.saveToFile(tmpPath)) {
        applyProc.command = [lock.wallreelCli, "set-frame", tmpPath, vpath, String(posMs)]
        applyProc.running = true
      } else {
        // Option 3 automatic fallback: fast JPEG ffmpeg extraction.
        lock.runFallbackCapture(vpath, posMs)
      }
    })
    if (!grabbed) lock.runFallbackCapture(vpath, posMs)
  }

  Process {
    id: applyProc
    onRunningChanged: {
      if (!running && lock.unlockInFlight) lock.finishUnlock()
    }
  }

  // Hard ceiling so unlock can never hang regardless of GPU/ffmpeg latency.
  Timer {
    id: unlockFailsafe
    interval: 950
    onTriggered: lock.finishUnlock()
  }

  // Smooth macOS glide duration (~280ms) before grabbing the exact landing frame.
  Timer {
    id: decelTimer
    interval: 280
    onTriggered: lock.commitCurrentFrame()
  }

  onUnlockPlaybackChanged: {
    if (!unlockPlayback) return
    if (!lock.smoothUnlockEnabled || !lock.hasVideoBg || lock.videoFailed || !playerLoader.item) {
      finishUnlock()
      return
    }
    unlockInFlight = true
    unlockDoneEmitted = false
    unlockFailsafe.restart()
    playerLoader.item.rampDown()
    decelTimer.restart()
  }

  onMappedChanged: {
    if (mapped) {
      unlockInFlight = false
      unlockDoneEmitted = false
      if (playerLoader.item) playerLoader.item.resetRate()
    }
  }

  onVideoUrlChanged: videoFailed = false

  // Background source: static desktop wallpaper underneath with looping video
  // fading smoothly in on lock.
  Item {
    id: bgSource
    anchors.fill: parent

    Wallpaper {
      anchors.fill: parent
      lock: lock
      blur: 0.0; dim: 0.0; contrast: 0.0; vignette: false
    }

    Loader {
      id: playerLoader
      anchors.fill: parent
      active: lock.mapped && lock.hasVideoBg && !lock.videoFailed
      sourceComponent: Item {
        readonly property bool ready: player.hasVideo && player.error === MediaPlayer.NoError
        readonly property bool showing: player.hasVideo && player.playbackState === MediaPlayer.PlayingState
        readonly property Item outItem: videoOut

        function sync() {
          if (lock.unlockInFlight) return
          if (lock.videoPlaying && lock.screenAwake) player.play()
          else player.pause()
        }
        function pauseNow() { player.pause() }
        function resetRate() { rateRamp.stop(); player.playbackRate = 1.0 }
        function rampDown() { rateRamp.restart() }

        NumberAnimation {
          id: rateRamp
          target: player
          property: "playbackRate"
          from: 1.0
          to: 0.14
          duration: 280
          easing.type: Easing.OutCubic
        }

        MediaPlayer {
          id: player
          source: lock.videoUrl
          videoOutput: videoOut
          loops: MediaPlayer.Infinite
          audioOutput: AudioOutput { muted: true }
          onPositionChanged: {
            if (lock.mapped && !lock.snapshotMode && position > 0) lock.lastPosMs = Math.floor(position)
          }
          onErrorOccurred: function(error, errorString) {
            lock.videoFailed = true
            console.warn("Oma-Sora lock: cannot play", lock.videoUrl, errorString)
          }
        }

        VideoOutput {
          id: videoOut
          anchors.fill: parent
          fillMode: VideoOutput.PreserveAspectCrop
          opacity: lock.videoShowing || lock.unlockInFlight ? 1 : 0
          Behavior on opacity { NumberAnimation { duration: 420; easing.type: Easing.OutCubic } }
        }

        Component.onCompleted: sync()
      }
    }
  }

  Rectangle { anchors.fill: parent; color: Qt.rgba(0, 0, 0, lock.scrimDim) }

  Rectangle {
    anchors.fill: parent
    opacity: lock.unlockPlayback ? 0 : 1
    Behavior on opacity { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
    gradient: Gradient {
      GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.28) }
      GradientStop { position: 0.45; color: Qt.rgba(0, 0, 0, 0.04) }
      GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.42) }
    }
  }

  onVideoPlayingChanged: if (playerLoader.item) playerLoader.item.sync()
  onScreenAwakeChanged: if (playerLoader.item) playerLoader.item.sync()

  Item {
    id: gate
    width: 1; height: 1
    focus: !lock.showPrompt
    Keys.onPressed: function(event) {
      if (!lock.inputEnabled) return
      lock.wakeRequested()
      if (lock.inputBlocked) { event.accepted = true; return }
      if (event.key === Qt.Key_Space || event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
        lock.promptOpen = true
        event.accepted = true
      }
    }
  }

  MouseArea {
    anchors.fill: parent
    hoverEnabled: true
    onClicked: {
      var wasBlocked = lock.inputBlocked
      lock.wakeRequested()
      if (!wasBlocked && !lock.showPrompt) lock.promptOpen = true
      lock.forcePasswordFocus()
    }
    onPositionChanged: lock.wakeRequested()
  }

  // Lock screen UI chrome — fades smoothly away as video glides to a stop.
  Item {
    id: chrome
    anchors.fill: parent
    opacity: lock.unlockPlayback ? 0 : 1
    Behavior on opacity { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }

    Item {
      id: clockWrap
      visible: !lock.hideTime
      anchors.horizontalCenter: parent.horizontalCenter
      anchors.top: parent.top
      anchors.topMargin: Math.round(lock.height * 0.065)
      width: clockContent.implicitWidth + 32
      height: clockContent.implicitHeight + 24

      ShaderEffectSource {
        id: clockBgSample
        anchors.fill: parent
        sourceItem: bgSource
        sourceRect: Qt.rect(clockWrap.x, clockWrap.y, clockWrap.width, clockWrap.height)
        live: true; hideSource: false; visible: false
      }

      Item {
        id: clockMask
        anchors.fill: parent; visible: false; layer.enabled: true; layer.smooth: true
        Column {
          anchors.centerIn: parent
          spacing: -Math.round(lock.clockSize * 0.06)
          Text { anchors.horizontalCenter: parent.horizontalCenter; text: lock.date("ddd d MMM"); color: "white"; font.family: lock.uiFont; font.pixelSize: lock.dateSize; font.weight: Font.DemiBold }
          Text { anchors.horizontalCenter: parent.horizontalCenter; text: lock.clock("HH:mm"); color: "white"; font.family: lock.uiFont; font.pixelSize: lock.clockSize; font.weight: Font.Bold; font.letterSpacing: -3; lineHeight: 0.92 }
        }
      }

      MultiEffect {
        anchors.fill: parent
        source: clockBgSample
        autoPaddingEnabled: false
        blurEnabled: true; blur: 0.65; blurMax: 32; brightness: 0.22; saturation: 0.15
        maskEnabled: true; maskSource: clockMask; maskThresholdMin: 0.35; maskSpreadAtMin: 0.08
      }

      Column {
        id: clockContent
        anchors.centerIn: parent
        spacing: -Math.round(lock.clockSize * 0.06)
        layer.enabled: true
        layer.effect: MultiEffect { shadowEnabled: true; shadowColor: Qt.rgba(0, 0, 0, 0.35); shadowBlur: 0.7; shadowVerticalOffset: 2 }
        Text { anchors.horizontalCenter: parent.horizontalCenter; text: lock.date("ddd d MMM"); color: Qt.rgba(1, 1, 1, 0.56); font.family: lock.uiFont; font.pixelSize: lock.dateSize; font.weight: Font.DemiBold }
        Text { anchors.horizontalCenter: parent.horizontalCenter; text: lock.clock("HH:mm"); color: Qt.rgba(1, 1, 1, 0.48); font.family: lock.uiFont; font.pixelSize: lock.clockSize; font.weight: Font.Bold; font.letterSpacing: -3; lineHeight: 0.92 }
      }
    }

    Column {
      anchors.horizontalCenter: parent.horizontalCenter
      anchors.bottom: parent.bottom
      anchors.bottomMargin: Math.round(lock.height * 0.06)
      spacing: 10

      Avatar {
        anchors.horizontalCenter: parent.horizontalCenter
        lock: lock; width: 58; fontSize: Math.round(Style.font.baseSize * 2.1)
        borderWidth: 1; borderColor: Qt.rgba(1, 1, 1, 0.35)
      }

      Text {
        anchors.horizontalCenter: parent.horizontalCenter
        text: lock.displayName; textFormat: Text.PlainText
        color: Qt.rgba(1, 1, 1, 0.95)
        font.family: lock.uiFont; font.pixelSize: Style.font.heading; font.weight: Font.DemiBold
        layer.enabled: true
        layer.effect: MultiEffect { shadowEnabled: true; shadowColor: Qt.rgba(0, 0, 0, 0.55); shadowBlur: 0.7; shadowVerticalOffset: 1 }
      }

      Item {
        id: fieldWrap
        anchors.horizontalCenter: parent.horizontalCenter
        width: 280; height: lock.showPrompt ? 44 : 0
        opacity: lock.showPrompt ? 1 : 0
        visible: lock.showPrompt || opacity > 0
        clip: true
        Behavior on height { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
        Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

        PasswordField {
          id: field
          lock: lock; anchors.centerIn: parent
          width: 280; height: 44; radius: height / 2
          outlineThickness: 1; fontScale: 0.92; showLockGlyph: false
          placeholder: lock.tr("Enter Password")
          color: Qt.rgba(0, 0, 0, 0.34); textColor: Qt.rgba(1, 1, 1, 0.95)
          mutedColor: Qt.rgba(1, 1, 1, 0.65); outlineColor: Qt.rgba(1, 1, 1, 0.28)
        }
      }

      Text {
        anchors.horizontalCenter: parent.horizontalCenter
        opacity: lock.snapshotMode ? 0 : 1
        text: !lock.showPrompt
          ? (lock.fingerprintConfigured ? lock.fingerprintHint(lock.tr("Press Space or touch sensor")) : lock.tr("Press Space to unlock"))
          : (lock.failedAttempts > 0
            ? lock.tr(lock.failedAttempts === 1 ? "1 failed attempt" : "%1 failed attempts").arg(lock.failedAttempts)
            : (lock.fingerprintConfigured ? lock.fingerprintHint(lock.tr("Your password or fingerprint is required")) : lock.tr("Your password is required to unlock")))
        textFormat: Text.PlainText
        color: lock.failedAttempts > 0 ? Commons.Color.lock.textError : Qt.rgba(1, 1, 1, 0.78)
        font.family: lock.uiFont; font.pixelSize: Style.font.bodySmall
        layer.enabled: true
        layer.effect: MultiEffect { shadowEnabled: true; shadowColor: Qt.rgba(0, 0, 0, 0.55); shadowBlur: 0.6; shadowVerticalOffset: 1 }
      }
    }
  }
}
